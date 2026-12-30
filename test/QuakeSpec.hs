module QuakeSpec (tests) where

import Control.Concurrent
import Control.Concurrent.STM (atomically, retry)
import qualified Control.Exception as E
import Control.Monad (forever)
import Control.Monad.State
import Data.List (isInfixOf, isPrefixOf)
import GHC.Conc (threadStatus, ThreadStatus (..), BlockReason (..))
import Check
import Tilde.Example.Wrap
import Tilde.Example.World
import Tilde.Core
import Tilde.Quake
import Tilde.Mailbox

ticker :: Client (Cmd :+: Yield) ()
ticker = forever (send (InL Tick) >> send (InR Yield))

data Probe r where
  Block :: MVar () -> MVar () -> Probe ()
  Cleanup :: MVar () -> MVar () -> MVar () -> MVar () -> Probe ()
  Ping :: Probe Int

instance Interp Probe (StateT () IO) where
  interp Ping = pure 42
  interp (Block entered cleaned) = liftIO $
    (putMVar entered () >> atomically retry) `E.finally` putMVar cleaned ()
  interp (Cleanup started cleaning release cleaned) = liftIO $
    (putMVar started () >> atomically retry) `E.finally`
      (putMVar cleaning () >> takeMVar release >> putMVar cleaned ())

-- The synchronous throwTo blocks until the recipient accepts the exception.
-- Observe the sender to establish that an interruption really is pending.
awaitThrow :: ThreadId -> IO ()
awaitThrow tid = threadStatus tid >>= \case
  ThreadBlocked BlockedOnException -> pure ()
  ThreadFinished -> pure ()
  ThreadDied -> fail "interrupter died"
  _ -> yield >> awaitThrow tid

tests :: [IO Bool]
tests =
  [ withServer world0 ticker $ \ep -> do
      let con = restrict inject ep
      Right t1 <- submit ep Tick
      Right t2 <- submit ep Tick
      a <- liftIO (check "host tick between two distinct drains" True (t2 > t1 + 1))
      Right () <- submit con (CTake "lamp")
      Right s  <- submit con CLook
      b <- liftIO (check "the console mutates the running program's state" True ("bag=[\"lamp\"]" `isInfixOf` s))
      f <- submit con (CTake "sword")
      c <- liftIO (check "command failure" (Left (CommandError "no sword here")) f)
      again <- submit con CLook
      let scrub = unwords . filter (not . ("t=" `isPrefixOf`)) . words
      d <- liftIO (check "the server answers after rollback" (Right (scrub s)) (fmap scrub again))
      pure (and [a, b, c, d])
  , withServer world0 (pure ()) $ \ep -> do
      r <- submit ep Tick
      liftIO (check "finished host" (Left ServerExited) r)
  , do r <- withServer world0 ticker (\_ -> pure "scope ended")
       check "callback return stops host" "scope ended" r
  , do r <- E.try (withServer world0 ticker (\_ -> liftIO (E.throwIO (userError "callback failed")))) :: IO (Either IOError ())
       check "callback exception propagates" True (either (const True) (const False) r)
  , withMailbox $ \mb -> do
      answered <- atomically (enqueue mb Ping)
      entered <- newEmptyMVar
      cleaned <- newEmptyMVar
      interrupted <- atomically (enqueue mb (Block entered cleaned))
      behind <- atomically (enqueue mb Ping)
      tid <- forkIO (evalStateT (drain mb) ())
      takeMVar entered
      queued <- atomically (enqueue mb Ping)
      killThread tid
      takeMVar cleaned
      replies <- atomically ((,,,) <$> answered <*> interrupted <*> behind <*> queued)
      late <- submit (endpoint mb) Ping
      check "a cancelled drain wakes in-flight, flushed, queued and later callers"
        ((Right 42, Left ServerExited, Left ServerExited, Left ServerExited), Left ServerExited)
        (replies, late)
  , do entered <- newEmptyMVar
       cleaned <- newEmptyMVar
       withServerGrace 10000 () (send (InL (Block entered cleaned))) $ \_ ->
         liftIO (takeMVar entered)
       tryTakeMVar cleaned >>= check "non-yielding host cancelled and joined before return" (Just ())
  , do started <- newEmptyMVar
       cleaning <- newEmptyMVar
       release <- newEmptyMVar
       cleaned <- newEmptyMVar
       returned <- newEmptyMVar
       let work = send (InL (Cleanup started cleaning release cleaned))
       owner <- forkFinally
         (withServerGrace 0 () work (\_ -> liftIO (takeMVar started)) >> E.allowInterrupt)
         (\r -> do
            done <- tryReadMVar cleaned
            putMVar returned (either E.fromException (const Nothing) r,done))
       takeMVar cleaning
       killer <- forkIO (killThread owner)
       awaitThrow killer
       putMVar release ()
       takeMVar returned >>= check "interruption of the owner is deferred through host cleanup"
         (Just E.ThreadKilled,Just ())
  ]
