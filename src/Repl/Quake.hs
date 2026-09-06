-- | The Quake cell: a console attached to a program that is already running.
-- Two clients (program, console) share one ambient server; the program chooses
-- when the console may run ('Yield'); the mailbox is the endpoint (spec §3.8–3.9).
module Repl.Quake (Yield (..), withServer) where

import Control.Concurrent
import Control.Concurrent.STM
import Control.Exception (finally, mask)
import Control.Monad (forM_, when)
import Control.Monad.State
import Repl.Core
import Repl.IO ()

-- | A program-chosen point at which pending console commands run.
data Yield r where
  Yield :: Yield ()

data Pending cmd = forall r. Pending (cmd r) (MVar (Either Err r))

data Mailbox cmd = Mailbox { queue :: TQueue (Pending cmd), alive :: TVar Bool }

-- | Frame pacing applied at each Yield, in microseconds.
frame :: Int
frame = 100000

-- | Run @program@ under its interpreter for the duration of the callback, handing the
-- callback an endpoint to the running server. The rank-2 @s@ keeps the endpoint
-- inside the scope; the bracket stops the server (at its next Yield) when the scope ends.
-- The contract is cooperative: a program that never 'Yield's cannot be stopped, and
-- 'withServer' will wait for it forever.
withServer :: Interp cmd (StateT st IO)
           => st -> Client (cmd :+: Yield) ()
           -> (forall s. Endpoint s cmd IO -> IO a) -> IO a
withServer st0 program k = do
  q    <- newTQueueIO
  live <- newTVarIO True
  stop <- newTVarIO False
  done <- newEmptyMVar
  let mb = Mailbox q live
      -- Refuse new submissions, and answer any that raced in.
      shutdown = do
        leftovers <- atomically (writeTVar live False >> flushTQueue q)
        forM_ leftovers $ \(Pending _ slot) -> putMVar slot (Left serverExited)
  mask $ \restore -> do
    _ <- forkIO $ (evalStateT (serve mb stop program) st0 `finally` shutdown) `finally` putMVar done ()
    restore (k (endpoint mb)) `finally` (atomically (writeTVar stop True) >> takeMVar done)

serve :: Interp cmd (StateT st IO)
      => Mailbox cmd -> TVar Bool -> Client (cmd :+: Yield) () -> StateT st IO ()
serve mb stop = go
  where
    go (Pure ())            = pure ()
    go (Step (InL c) k)     = interp c >>= go . k
    go (Step (InR Yield) k) = do
      drain mb
      halt <- liftIO (readTVarIO stop)
      if halt then pure () else liftIO (threadDelay frame) >> go (k ())

-- | Answer every pending console command in the server's own monad, under try.
drain :: Interp cmd (StateT st IO) => Mailbox cmd -> StateT st IO ()
drain mb = do
  ps <- liftIO (atomically (flushTQueue (queue mb)))
  forM_ ps $ \(Pending c slot) -> try (interp c) >>= liftIO . putMVar slot

endpoint :: Mailbox cmd -> Endpoint s cmd IO
endpoint mb = Endpoint $ \c -> do
  slot <- newEmptyMVar
  accepted <- atomically $ do
    a <- readTVar (alive mb)
    when a (writeTQueue (queue mb) (Pending c slot))
    pure a
  if accepted then takeMVar slot else pure (Left serverExited)
