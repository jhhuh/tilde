-- | Two ways to run the same repl over the same DSL:
--   repl-theory standalone   — frontend and server share StateT World IO (endpoint = local)
--   repl-theory              — Quake: the world ticks on its own thread; the console attaches
module Main (main) where

import Control.Monad (forever)
import Control.Monad.State (StateT, evalStateT)
import System.Environment (getArgs)
import Example.Wrap
import Example.World
import Repl.Core
import Repl.IO ()
import Repl.Loop
import Repl.Quake

ticker :: Client (Cmd :+: Yield) ()
ticker = forever (send (InL Tick) >> send (InR Yield))

main :: IO ()
main = getArgs >>= \case
  ["standalone"] ->
    evalStateT (repl @String (local :: Endpoint () Console (StateT World IO))) world0
  _ -> do
    putStrLn "world is ticking; try: look, take lamp, take \\ (multiline), :quit"
    withServer world0 ticker $ \ep -> repl @String (restrict inject ep)
