module QuakeSpec (tests) where

import Control.Concurrent (threadDelay)
import qualified Control.Exception as E
import Control.Monad (forever)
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
      threadDelay 350000
      Right t2 <- submit ep Tick
      a <- check "the program keeps running between console commands" True (t2 > t1 + 1)
      Right () <- submit con (CTake "lamp")
      Right s  <- submit con CLook
      b <- check "the console mutates the running program's state" True ("bag=[\"lamp\"]" `isInfixOf` s)
      f <- submit con (CTake "sword")
      c <- check "a failing console command does not kill the server" (Left "no sword here") f
      again <- submit con CLook
      d <- check "the server is still answering after the failure" True (either (const False) (const True) again)
      pure (and [a, b, c, d])
  , withServer world0 (pure ()) $ \ep -> do
      threadDelay 50000
      r <- submit ep Tick
      check "submitting after the program has finished reports server exit" (Left serverExited) r
  , do r <- withServer world0 ticker (\_ -> pure "scope ended")
       check "withServer returns once the callback does (server stopped at Yield)" "scope ended" r
  , do r <- E.try (withServer world0 ticker (\_ -> E.throwIO (userError "callback failed"))) :: IO (Either IOError ())
       check "a throwing callback still stops and joins the server, and rethrows" True (either (const True) (const False) r)
  , withServer world0 ticker $ \ep -> do
      let con = restrict inject ep
      before <- submit con CLook
      _      <- submit con (CTake "sword")
      after  <- submit con CLook
      -- both looks happen at the same tick only if no frame elapsed between them; compare bag/here, not t=
      let scrub = unwords . filter (not . ("t=" `isPrefixOf`)) . words
      check "a failing console command leaves the world unchanged (rollback)" (fmap scrub before) (fmap scrub after)
  , withServer world0 (send (InR Yield)) $ \ep -> do
      -- the program yields once (draining nothing) and then ends; submitting inside its 100 ms frame
      -- enqueues the command, which shutdown must then answer rather than strand
      threadDelay 20000
      r <- submit ep Tick
      check "a command that raced into the mailbox before exit is answered with server exit" (Left serverExited) r
  ]
