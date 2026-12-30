-- | Adapters for applications whose existing operations all return text.
module App.Console (Dispatch, console, operator, polling, pathArg, readBounded, invalid, rows) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (race_)
import Control.Monad (forever)
import Data.List (intercalate)
import System.Environment (getArgs)
import System.Exit (die)
import Text.Read (readMaybe)
import Tilde.Core
import Tilde.IO (throwErr)
import Tilde.Loop
import Tilde.Print
import Tilde.Read

type Dispatch = [String] -> IO String

data Line r where
  Line :: [String] -> Line String

instance Parse String Line where
  parse ls = case words (unwords ls) of
    [":quit"] -> QuitCmd
    [] -> Invalid
    ws -> Complete (Some (Line ws))

instance Render String Line where
  render (Resp (Line _) s) = s

operator :: Dispatch -> Endpoint () Line IO
operator dispatch = Endpoint $ \(Line ws) ->
  either (Left . CommandError) Right <$> try (dispatch ws)

console :: String -> Dispatch -> IO ()
console usage dispatch = do
  putStrLn help
  repl @String (operator handle)
  where
    help = usage ++ " | help | :quit"
    handle ["help"] = pure help
    handle ws = dispatch ws

polling :: Int -> IO () -> IO () -> IO ()
polling micros tick = race_ (forever (threadDelay micros >> tick))

pathArg :: FilePath -> IO FilePath
pathArg fallback = getArgs >>= \case
  [] -> pure fallback
  [p] -> pure p
  _ -> die "expected a single path"

invalid :: IO a
invalid = throwErr "unknown command or arguments (try help)"

rows :: [String] -> String
rows [] = "(empty)"
rows xs = intercalate "\n" xs

-- Read via Integer so an out-of-range ID cannot wrap onto an existing row.
readBounded :: forall a. (Bounded a, Integral a) => String -> Maybe a
readBounded s = do
  n <- readMaybe @Integer s
  if n >= toInteger (minBound @a) && n <= toInteger (maxBound @a)
    then Just (fromInteger n)
    else Nothing
