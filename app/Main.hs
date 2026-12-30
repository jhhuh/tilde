-- | Run the World console. @tilde standalone@ submits commands locally.
-- With @tilde@ the world ticks on its own thread between submissions.
module Main (main) where

import Control.Monad (forever)
import Control.Concurrent (threadDelay)
import Control.Monad.IO.Class (liftIO)
import Control.Monad.State (StateT, evalStateT)
import System.Environment (getArgs)
import Tilde.Core
import Tilde.Example.World
import Tilde.Example.Wrap
import Tilde.IO ()
import Tilde.Loop
import Tilde.Quake

data Pace r where Wait :: Pace ()

instance Interp Pace (StateT World IO) where
  interp Wait = liftIO (threadDelay 100000)

ticker :: Client ((Cmd :+: Pace) :+: Yield) ()
ticker = forever $ do
  _ <- send (InL (InL Tick))
  send (InR Yield)
  send (InL (InR Wait))

main :: IO ()
main = getArgs >>= \case
  ["standalone"] ->
    let ep = local :: Endpoint () Console (StateT World IO)
    in evalStateT (repl @String ep) world0
  _ -> do
    putStrLn "world is ticking; try: look, take lamp, take \\ (multiline), :quit"
    withServer world0 ticker $ \ep -> repl @String (restrict (InL . inject) ep)
