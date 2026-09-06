module IOSpec (tests) where

import Control.Monad.State
import Check
import Repl.Core
import Repl.IO

tests :: [IO Bool]
tests =
  [ do r <- try (throwErr "boom" :: IO Int)
       check "Try IO observes a DSL failure as a value" (Left "boom") r
  , do r <- try (pure 7 :: IO Int)
       check "Try IO passes success through" (Right 7) r
  , do r <- runStateT (try (modify (+ 1) >> throwErr "x" :: StateT Int IO ())) 0
       check "Try over StateT rolls state back on failure" (Left "x", 0) r
  , do r <- runStateT (try (modify (+ 1) :: StateT Int IO ())) 0
       check "Try over StateT keeps state on success" (Right (), 1) r
  ]
