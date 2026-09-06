module QuakeSpec (tests) where

import Control.Concurrent (threadDelay)
import qualified Control.Exception as E
import Control.Monad (forever)
import Control.Monad.IO.Class (liftIO)
import Data.List (isInfixOf, isPrefixOf)
import Check
import Example.Wrap
import Example.World
import Repl.Core
import Repl.Quake

-- A program that was never written for a console: tick forever, yielding each frame.
ticker :: Client (Cmd :+: Yield) ()
ticker = forever (send (InL Tick) >> send (InR Yield))

tests :: [IO Bool]
tests =
  [ withServer world0 ticker $ \ep -> do
      let con = restrict inject ep
      Right t1 <- submit ep Tick
      liftIO (threadDelay 350000)
      Right t2 <- submit ep Tick
      a <- liftIO (check "the program keeps running between console commands" True (t2 > t1 + 1))
      Right () <- submit con (CTake "lamp")
      Right s  <- submit con CLook
      b <- liftIO (check "the console mutates the running program's state" True ("bag=[\"lamp\"]" `isInfixOf` s))
      f <- submit con (CTake "sword")
      c <- liftIO (check "a failing console command does not kill the server" (Left "no sword here") f)
      again <- submit con CLook
      d <- liftIO (check "the server is still answering after the failure" True (either (const False) (const True) again))
      pure (and [a, b, c, d])
  , withServer world0 (pure ()) $ \ep -> do
      liftIO (threadDelay 50000)
      r <- submit ep Tick
      liftIO (check "submitting after the program has finished reports server exit" (Left serverExited) r)
  , do r <- withServer world0 ticker (\_ -> pure "scope ended")
       check "withServer returns once the callback does (server stopped at Yield)" "scope ended" r
  , do r <- E.try (withServer world0 ticker (\_ -> liftIO (E.throwIO (userError "callback failed")))) :: IO (Either IOError ())
       check "a throwing callback still stops and joins the server, and rethrows" True (either (const True) (const False) r)
  , withServer world0 ticker $ \ep -> do
      let con = restrict inject ep
      before <- submit con CLook
      _      <- submit con (CTake "sword")
      after  <- submit con CLook
      -- both looks happen at the same tick only if no frame elapsed between them; compare bag/here, not t=
      let scrub = unwords . filter (not . ("t=" `isPrefixOf`)) . words
      liftIO (check "a failing console command leaves the world unchanged (rollback)" (fmap scrub before) (fmap scrub after))
  , withServer world0 (send (InR Yield)) $ \ep -> do
      -- the program yields once (draining nothing) and then ends; submitting inside its 100 ms frame
      -- enqueues the command, which shutdown must then answer rather than strand
      liftIO (threadDelay 20000)
      r <- submit ep Tick
      liftIO (check "a command that raced into the mailbox before exit is answered with server exit" (Left serverExited) r)
  ]

-- The region now rejects escapes at the type level. Both of these fail to compile:
-- the callback's @s@ is rigid, and nothing whose type mentions it can be named
-- outside. GHC 9.10 reports the first as
--   Couldn't match type 's1' with 's'
--     Expected: Endpoint s1 Cmd (Region s)
--       Actual: Endpoint s1 Cmd (Region s1)
-- and the second as "Couldn't match type 's' with '()'".
--
-- escape :: IO (Cmd Int -> Region s (Either Err Int))
-- escape = withServer world0 (pure ()) (\ep -> pure (submit ep))
--
-- escape' :: IO ()
-- escape' = do
--   ref <- newIORef (Endpoint (\_ -> pure (Left "")) :: Endpoint () Cmd (Region ()))
--   withServer world0 (pure ()) (\ep -> liftIO (writeIORef ref (Endpoint (submit ep))))
