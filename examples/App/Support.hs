-- | Command-line options, display conventions and timers shared by the applications.
module App.Support (polling, pathArg, rows) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (race_)
import Control.Monad (forever)
import Data.List (intercalate)
import System.Environment (getArgs)
import System.Exit (die)

polling :: Int -> IO () -> IO () -> IO ()
polling micros tick = race_ (forever (threadDelay micros >> tick))

pathArg :: FilePath -> IO FilePath
pathArg fallback = getArgs >>= \case
  [] -> pure fallback
  [p] -> pure p
  _ -> die "expected a single path"

rows :: [String] -> String
rows [] = "(empty)"
rows xs = intercalate "\n" xs
