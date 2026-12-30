{-# LANGUAGE RoleAnnotations #-}
-- | A cooperative program and its console share one StateT run.
module Tilde.Quake (Yield (..), Region, withServer, withServerGrace) where

import Control.Concurrent
import Control.Concurrent.STM
import Control.Exception (finally, mask, uninterruptibleMask_)
import Control.Monad (unless)
import Control.Monad.State
import Tilde.Core
import Tilde.IO ()
import Tilde.Mailbox
import Tilde.Print (Print)
import Tilde.Read (Raw)

data Yield r where
  Yield :: Yield ()

-- Keep both the constructor and the runner private. In particular, coerce
-- must not be able to retag an action for execution in a later callback.
type role Region nominal representational
newtype Region s a = Region { unRegion :: IO a }
  deriving (Functor, Applicative, Monad, MonadFail, MonadIO)

instance Interp (Raw i) IO => Interp (Raw i) (Region s) where
  interp = Region . interp

instance Interp (Print i cmd) IO => Interp (Print i cmd) (Region s) where
  interp = Region . interp

withServer :: Interp cmd (StateT st IO)
           => st -> Client (cmd :+: Yield) ()
           -> (forall s. Endpoint s cmd (Region s) -> Region s a) -> IO a
withServer = withServerGrace 1000000

-- | Grace in microseconds. Cancellation is a request, not a deadline:
-- a host masking indefinitely or stuck in foreign code can block the join.
withServerGrace :: Interp cmd (StateT st IO)
                => Int -> st -> Client (cmd :+: Yield) ()
                -> (forall s. Endpoint s cmd (Region s) -> Region s a) -> IO a
withServerGrace grace st program k = withMailbox $ \mb -> mask $ \restore -> do
  stop <- newTVarIO False
  done <- newEmptyTMVarIO
  let finish = closeMailbox mb >> atomically (putTMVar done ())
      work = evalStateT (serve mb stop program) st
  tid <- forkIOWithUnmask $ \unmask -> unmask work `finally` finish
  let shutdown = uninterruptibleMask_ $ do
        atomically (writeTVar stop True)
        expired <- registerDelay (max 0 grace)
        let joined = readTMVar done
        clean <- atomically $
          (joined >> pure True) `orElse` (readTVar expired >>= check >> pure False)
        unless clean (killThread tid >> atomically joined)
  restore (unRegion (k (Endpoint (Region . submit (endpoint mb))))) `finally` shutdown

serve :: Interp cmd (StateT st IO)
      => Mailbox cmd -> TVar Bool -> Client (cmd :+: Yield) () -> StateT st IO ()
serve mb stop = go
  where
    go (Pure ()) = pure ()
    go (Step (InL c) k) = interp c >>= go . k
    go (Step (InR Yield) k) = do
      drain mb
      halt <- liftIO (readTVarIO stop)
      unless halt (go (k ()))
