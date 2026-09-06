module QuakeSpec (tests) where

import Control.Concurrent (threadDelay)
import Control.Monad (forever)
import Data.List (isInfixOf)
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
  ]
