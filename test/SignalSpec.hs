module SignalSpec (tests) where

import App.Signal (Action(..), Body(..), Impulse, Velocity, choose, describe, plainVelocity, velocity)
import Check (check)
import Control.Concurrent.Async (Async, cancel, concurrently, link, mapConcurrently, poll, wait, withAsync)
import Control.Concurrent.STM (atomically)
import qualified Control.Concurrent.STM as STM
import Control.Exception (try)
import Control.Monad (forM_, replicateM_, unless)
import Data.Either (rights)
import Data.Functor.Identity (runIdentity)
import Data.List (sort)
import Tilde.Core (Client(..), SubmitFailure(..), send)
import Tilde.Signal (Call, around)
import Tilde.Signal.Queue
import System.Mem (performMajorGC)

silent :: Client Call Double
silent = around @Velocity (error "silent input forced") (const 9)

tests :: [IO Bool]
tests =
  [ check "empty channel instance neither pauses nor inspects the input" (Just 9)
      (case silent of Pure v -> Just v; Step {} -> Nothing)
  , check "Identity skips even an enabled site without changing demand" 7
      (runIdentity (around @Impulse (error "forced unused input") (const 7)))
  , velocity (Body 3 2) >>= check "ordinary IO skips both sites" 16
  , check "plain velocity agrees with the original calculation" True
      (and [plainVelocity (Body n k) == 10 + k * fromIntegral n
           | n <- [-4,0,3,17], k <- [-2,0,1.25,4]])
  , scenario "the queue handles arbitrary typed clients and nested replies" typedQueue
  , scenario "live impulse, silent velocity, FIFO and typed approval" order
  , scenario "a peer arrives while two handlers are nested" nested
  , scenario "cancellation and shutdown release pending calls" cleanup
  , scenario "a competing reply cannot reach the next caller" (replicateM_ 20 raceReplies)
  , scenario "a reply committed before shutdown wins" (replicateM_ 20 raceClose)
  , scenario "64 concurrent callers get their own results" burst
  ]
  where
    scenario name action = check name (Right ()) =<< try @IOError action

expect :: (Show a, Eq a) => a -> a -> IO ()
expect want got = unless (want == got) $ fail ("wanted " ++ show want ++ ", got " ++ show got)

data Request r where
  Number :: Request Int
  Approve :: Int -> Request Bool

typedQueue :: IO ()
typedQueue = do
  let answer :: Decision Request
      answer Number = Right $ do
        ok <- send (Approve 7)
        pure (if ok then 7 else 0)
      answer (Approve n) = Right (pure (n < 10))
  q <- newQueue
  withAsync (drive q "caller" (send Number)) $ \job -> do
    link job
    forM_ [1,2] $ \i -> do
      expect i =<< atomically (awaitFront q >>= maybe STM.retry pure)
      expect (Right ()) =<< decide q i answer
    expect (Right 7) =<< wait job
    expect Nothing =<< atomically (awaitFront q)

ids :: Queue Call -> [Id] -> IO ()
ids q expected = atomically $ do
  entries <- snapshot q (const ())
  STM.check ([i | (i,_,_) <- entries] == expected)

front :: Queue Call -> [(Id,String,String)] -> IO ()
front q xs = do
  ids q [i | (i,_,_) <- xs]
  expect xs =<< atomically (snapshot q describe)

reply :: Queue Call -> Id -> Action -> IO ()
reply q n a = expect (Right ()) =<< decide q n (choose a)

worker :: Queue Call -> String -> Double -> (Async (Either SubmitFailure Double) -> IO ()) -> IO ()
worker q who factor use =
  withAsync (drive q who (velocity (Body 3 factor))) $ \a -> link a >> use a

order :: IO ()
order = do
  q <- newQueue
  worker q "A" 2 $ \a -> do
    ids q [1]
    worker q "B" 4 $ \b -> do
      ids q [1,2]
      expect (Left "next request is #1") =<< decide q 2 (choose Run)
      expect (Left "invalid input") =<< decide q 1 (choose (Consult "0.25"))
      reply q 1 (Consult "5")
      front q [(2,"B","physics.impulse 3"), (3,"A","physics.impulse 5")]
      replicateM_ 3 performMajorGC
      reply q 2 Run
      expect (Right 22) =<< wait b
      poll a >>= maybe (pure ()) (const (fail "parent returned prematurely"))
      reply q 3 (Return "7.25")
      front q [(4,"A","accept \"7.25\"")]
      expect (Left "invalid output") =<< decide q 4 (choose (Return "7.25"))
      reply q 4 (Return "True")
      expect (Right 17.25) =<< wait a
      expect Nothing =<< atomically (awaitFront q)

-- B arrives during A's handler. A's handler itself invokes a second handler.
nested :: IO ()
nested = do
  q <- newQueue
  worker q "A" 2 $ \a -> do
    ids q [1]
    reply q 1 (Consult "5")
    ids q [2]
    worker q "B" 4 $ \b -> do
      ids q [2,3]
      reply q 2 (Consult "7")
      front q [(3,"B","physics.impulse 3"), (4,"A","physics.impulse 7")]
      reply q 3 Run
      expect (Right 22) =<< wait b
      reply q 4 Run
      front q [(5,"A","accept \"14.0\"")]
      reply q 5 (Return "False")
      front q [(6,"A","accept \"10.0\"")]
      reply q 6 (Return "True")
      expect (Right 20) =<< wait a

cleanup :: IO ()
cleanup = do
  q <- newQueue
  worker q "A" 2 $ \a -> do
    ids q [1]
    reply q 1 (Consult "5")
    ids q [2]
    worker q "B" 4 $ \b -> do
      ids q [2,3]
      cancel a
      ids q [3]
      expect (Left "next request is #3") =<< decide q 2 (choose Run)
      reply q 3 (Consult "5")
      ids q [4]
      close q
      close q
      expect (Left ServerExited) =<< wait b
      ids q []
  worker q "late" 1 (\a -> expect (Left ServerExited) =<< wait a)

raceReplies :: IO ()
raceReplies = do
  q <- newQueue
  worker q "A" 2 $ \a -> do
    ids q [1]
    worker q "B" 4 $ \b -> do
      ids q [1,2]
      let pick x = decide q 1 (choose (Return x))
      (r,s) <- concurrently (pick "1") (pick "2")
      expect [()] (rights [r,s])
      expect (if r == Right () then Right 11 else Right 12) =<< wait a
      ids q [2]
      reply q 2 Run
      expect (Right 22) =<< wait b

raceClose :: IO ()
raceClose = do
  q <- newQueue
  worker q "A" 2 $ \a -> do
    ids q [1]
    (decision,()) <- concurrently (decide q 1 (choose Run)) (close q)
    let result = either (const (Left ServerExited)) (const (Right 16)) decision
    expect result =<< wait a
    ids q []

burst :: IO ()
burst = do
  q <- newQueue
  let jobs = [1..64] :: [Integer]
      spawn n = drive q (show n) (velocity (Body 3 (fromInteger n)))
  withAsync (mapConcurrently spawn jobs) $ \group -> do
    link group
    ids q jobs
    entries <- atomically (snapshot q describe)
    expect (sort (map show jobs)) (sort [name | (_,name,_) <- entries])
    mapM_ (\i -> reply q i Run) jobs
    expect [Right (10+3*fromInteger n) | n <- jobs] =<< wait group
    ids q []
