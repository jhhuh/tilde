-- | One state-owning consumer. Applications can drain at their own safe points.
module Tilde.Mailbox
  ( Mailbox, withMailbox, closeMailbox, enqueue, endpoint, drain ) where

import Control.Concurrent.STM
import Control.Exception (bracket, onException)
import Control.Monad (forM_, void)
import Control.Monad.State
import Tilde.Core
import Tilde.IO ()

data Pending cmd = forall r. Pending (cmd r) (TMVar (Either SubmitFailure r))
data Mailbox cmd = Mailbox (TQueue (Pending cmd)) (TVar Bool)

-- | Bracket the host loop. Escaped IO handles observe closure at runtime.
withMailbox :: (Mailbox cmd -> IO a) -> IO a
withMailbox = bracket (Mailbox <$> newTQueueIO <*> newTVarIO True) closeMailbox

closeMailbox :: Mailbox cmd -> IO ()
closeMailbox (Mailbox q live) = atomically $ do
  writeTVar live False
  void (flushTQueue q)

-- | Commit enqueue and wait in /separate/ transactions. Prefer a published
-- answer even when the server has subsequently stopped.
enqueue :: Mailbox cmd -> cmd r -> STM (STM (Either SubmitFailure r))
enqueue (Mailbox q live) c = do
  open <- readTVar live
  if not open then pure (pure (Left ServerExited)) else do
    slot <- newEmptyTMVar
    writeTQueue q (Pending c slot)
    pure $ readTMVar slot `orElse` (readTVar live >>= check . not >> pure (Left ServerExited))

endpoint :: Mailbox cmd -> Endpoint () cmd IO
endpoint mb = Endpoint $ \c -> atomically (enqueue mb c) >>= atomically

-- | Process one FIFO snapshot. A fatal interruption invalidates the entire
-- mailbox, including requests already removed from the queue.
drain :: forall cmd st. Interp cmd (StateT st IO) => Mailbox cmd -> StateT st IO ()
drain mb@(Mailbox q _) = StateT $ \s ->
  runStateT batch s `onException` closeMailbox mb
  where
    batch :: StateT st IO ()
    batch = do
      pending <- liftIO (atomically (flushTQueue q))
      forM_ pending $ \(Pending c slot) -> do
        result <- submit local c
        liftIO (atomically (putTMVar slot result))
