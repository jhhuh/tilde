{-# LANGUAGE GADTs, RankNTypes #-}
module App.Signal.Queue (Queue, Id, Decision, newQueue, close, drive, decide, snapshot, awaitFront) where

import Control.Concurrent.STM
import Control.Exception (bracket, bracket_)
import Control.Monad (forM_, when)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as M
import Tilde.Core (Client(..), SubmitFailure(..))

type Id = Integer
type Decision op = forall r. op r -> Either String (Client op r)

-- A single job has at most one outstanding request. A reply can itself emit.
data Ticket op where
  Ticket :: String -> op r -> TMVar (Maybe (Client op r)) -> Ticket op

-- Monotonic keys give FIFO order and allow removal on cancellation.
data State op = State { next :: !Id, live :: !Int, ready :: Map Id (Ticket op), closed :: Bool }
newtype Queue op = Queue (TVar (State op))

newQueue :: IO (Queue op)
newQueue = Queue <$> newTVarIO (State 1 0 M.empty False)

close :: Queue op -> IO ()
close (Queue q) = atomically $ do
  s <- readTVar q
  -- Every ticket still in the queue has an empty reply slot. Delivering
  -- shutdown here lets each worker wait on its own slot alone.
  forM_ (ready s) $ \(Ticket _ _ slot) -> putTMVar slot Nothing
  writeTVar q s { ready = M.empty, closed = True }

drive :: forall op a. Queue op -> String -> Client op a -> IO (Either SubmitFailure a)
drive (Queue q) name job = bracket_ (count 1) (count (-1)) (go job)
  where
    count n = atomically $ modifyTVar' q $ \s -> s { live = live s + n }
    go (Pure x) = pure (Right x)
    go (Step op resume) = do
      slot <- newEmptyTMVarIO
      let register = atomically $ do
            s <- readTVar q
            if closed s then pure Nothing else do
              let i = next s
              writeTVar q s { next = i + 1, ready = M.insert i (Ticket name op slot) (ready s) }
              pure (Just i)
          remove = mapM_ $ \i -> atomically $ do
            s <- readTVar q
            when (M.member i (ready s)) $ writeTVar q s { ready = M.delete i (ready s) }
      selected <- bracket register remove $ \case
        Nothing -> pure Nothing
        Just _ -> atomically (takeTMVar slot)
      case selected of
        Nothing -> pure (Left ServerExited)
        Just handler -> go (handler >>= resume)

-- Parse a decision outside STM. Recheck the monotonic ID at commit so a
-- cancelled or already answered request cannot redirect the decision.
decide :: Queue op -> Id -> Decision op -> IO (Either String ())
decide (Queue q) wanted choose = do
  s <- readTVarIO q
  case M.lookupMin (ready s) of
    Nothing -> pure (Left "empty queue")
    Just (i,Ticket _ op slot)
      | i /= wanted -> pure (Left ("next request is #" ++ show i))
      | otherwise -> case choose op of
          Left err -> pure (Left err)
          Right handler -> atomically $ do
            current <- readTVar q
            if M.member i (ready current) then do
              putTMVar slot (Just handler)
              writeTVar q current { ready = M.delete i (ready current) }
              pure (Right ())
            else pure (Left "expired request")

snapshot :: Queue op -> (forall r. op r -> t) -> STM [(Id,String,t)]
snapshot (Queue q) describe = do
  s <- readTVar q
  pure [(i,name,describe op) | (i,Ticket name op _) <- M.toAscList (ready s)]

-- Optional wait for a scripted step. The ordinary queue inspection never waits.
awaitFront :: Queue op -> STM (Maybe Id)
awaitFront (Queue q) = do
  s <- readTVar q
  case M.lookupMin (ready s) of
    Just (i,_) -> pure (Just i)
    Nothing | closed s || live s == 0 -> pure Nothing
            | otherwise -> retry
