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
    "more" -> Incomplete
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
  , let edits = traverse (runLine @Counter local) ["inc","boom","more","get","wat",":q"]
        result = runPure 0 ["untouched"] edits :: Either Err ([Response String String], Sess String String Int)
    in check "an editor submits whole lines without reading or printing"
         (Right ([Answer "ok",Failed "boom",Unparsed ["more"],Answer "1",Unparsed ["wat"],Bye],
                 ["untouched"],[],1))
         (fmap (\(rs,s) -> (rs,inputs s,outputs s,server s)) result)
  , check "editor sees Bye on server exit"
      (Right Bye) (fmap fst (runPure 0 [] (runLine dead "get")))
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
