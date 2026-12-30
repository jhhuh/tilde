module LoopSpec (tests) where

import Control.Monad.State
import Data.Proxy
import Check
import Tilde.Core
import Tilde.Read (Parse (..), ParseResult (..))
import Tilde.Loop
import Tilde.Print
import Tilde.Pure

data Counter r where
  Inc  :: Counter ()
  Get  :: Counter Int
  Boom :: Counter ()

instance Interp Counter (PureM i o Int) where
  interp Inc  = PureM (modify (\s -> s { server = server s + 1 }))
  interp Get  = PureM (gets server)
  interp Boom = PureM (modify (\s -> s { server = server s + 100 }) >> lift (Left "boom"))

instance Parse String Counter where
  parse ls = case unwords ls of
    "inc"  -> Complete (Some Inc)
    "get"  -> Complete (Some Get)
    "boom" -> Complete (Some Boom)
    ":q"   -> QuitCmd
    _      -> Invalid

instance Render String Counter where
  render (Resp Inc ())  = "ok"
  render (Resp Get n)   = show n
  render (Resp Boom ()) = "unreachable"

sess :: [String] -> ([Response String String], Int)
sess = runSession (Proxy :: Proxy Counter) 0

-- An endpoint whose server is already gone.
dead :: Endpoint () Counter (PureM String String Int)
dead = Endpoint (\_ -> pure (Left ServerExited))

tests :: [IO Bool]
tests =
  [ check "a session is a pure function of its input"
      ([Answer "ok", Answer "ok", Answer "2", Bye], 2) (sess ["inc", "inc", "get", ":q"])
  , check "unparsable input is reported and the loop continues"
      ([Unparsed ["wat"], Answer "0", Bye], 0) (sess ["wat", "get", ":q"])
  , check "a failing command is reported, rolled back, and the loop continues"
      ([Failed "boom", Answer "0", Bye], 0) (sess ["boom", "get", ":q"])
  , check "EOF ends the session without Bye" ([Answer "0"], 0) (sess ["get"])
  , check "a dead server ends the session with Bye and reads no further input"
      (Right ([Bye], ["get"]))
      (fmap (\((), s) -> (outputs s, inputs s)) (runPure 0 ["get", "get"] (repl @String dead)))
  , check "a command error named server exited does not terminate the session"
      (Right [Failed "server exited", Bye])
      (let ep = Endpoint (\_ -> pure (Left (CommandError "server exited"))) :: Endpoint () Counter (PureM String String Int)
       in fmap (outputs . snd) (runPure 0 ["get", ":q"] (repl @String ep)))
  , check "renderResponse formats every case"
      ["x", "?? a b", "error: e", "bye"]
      (map renderResponse [Answer "x", Unparsed ["a", "b"], Failed "e", Bye])
  ]
