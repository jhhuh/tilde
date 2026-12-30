module IOSpec (tests) where

import qualified Control.Exception as E
import Control.Exception (evaluate)
import Control.Monad.State
import Data.List (isPrefixOf)
import Data.IORef
import Data.Int (Int8)
import Check
import Tilde.Console
import Tilde.Core
import Tilde.IO
import Tilde.Loop (runLine)

tests :: [IO Bool]
tests =
  [ do r <- try (throwErr "boom" :: IO Int)
       check "Try IO observes a DSL failure as a value" (Left "boom") r
  , do r <- try (evaluate (error "kaboom") :: IO Int)
       check "Try IO also catches non-DSL exceptions" True (either (("kaboom" `isPrefixOf`)) (const False) r)
  , do r <- E.try (try (E.throwIO E.UserInterrupt :: IO Int)) :: IO (Either E.AsyncException (Either Err Int))
       check "Try IO rethrows asynchronous exceptions" (Left E.UserInterrupt) r
  , do r <- try (pure 7 :: IO Int)
       check "Try IO passes success through" (Right 7) r
  , do r <- runStateT (try (modify (+ 1) >> throwErr "x" :: StateT Int IO ())) 0
       check "Try over StateT rolls state back on failure" (Left "x", 0) r
  , do r <- runStateT (try (modify (+ 1) :: StateT Int IO ())) 0
       check "Try over StateT keeps state on success" (Right (), 1) r
  , do ref <- newIORef False
       let writeThenFail :: StateT Int IO ()
           writeThenFail = put 1 >> liftIO (writeIORef ref True) >> throwErr "late"
       result <- runStateT (try writeThenFail) 0
       visible <- readIORef ref
       check "StateT rollback leaves an external write visible" ((Left "late",0),True) (result,visible)
  , do seen <- newIORef []
       let dispatch ws = do
             modifyIORef' seen (ws :)
             case ws of
               ["fail"] -> throwErr "failure"
               _ -> pure (unwords ws)
       results <- traverse (runLine (operator dispatch)) ["  a\tb ", "", "fail", "ok", ":quit"]
       calls <- reverse <$> readIORef seen
       check "the text adapter splits words and handles empty input, failure and quit"
         ([Answer "a b",Unparsed [""],Failed "failure",Answer "ok",Bye],[["a","b"],["fail"],["ok"]])
         (results,calls)
  , check "numeric arguments reject overflow on either side"
      [Nothing,Just (-128),Just 127,Nothing,Nothing]
      (map (readBounded @Int8) ["-129","-128","127","128","1.0"])
  ]
