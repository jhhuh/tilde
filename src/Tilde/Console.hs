-- | A terminal console for applications that take words and return text.
module Tilde.Console (Dispatch, Line (..), operator, console, invalid, readBounded) where

import Text.Read (readMaybe)
import Tilde.Core
import Tilde.IO (throwErr)
import Tilde.Loop
import Tilde.Print
import Tilde.Read

type Dispatch = [String] -> IO String

-- | Words split on whitespace, with no shell quoting or expansion.
data Line r where
  Line :: [String] -> Line String

instance Parse String Line where
  parse ls = case words (unwords ls) of
    [":quit"] -> QuitCmd
    [] -> Invalid
    ws -> Complete (Some (Line ws))

instance Render String Line where
  render (Resp (Line _) s) = s

-- | Adapt a dispatcher for use with 'repl' or 'runLine'.
operator :: Dispatch -> Endpoint () Line IO
operator dispatch = fromHandler $ \(Line ws) -> dispatch ws

-- | Display usage, handle @help@ and @:quit@, and dispatch other nonempty lines.
console :: String -> Dispatch -> IO ()
console usage dispatch = do
  putStrLn help
  repl @String (operator handle)
  where
    help = usage ++ " | help | :quit"
    handle ["help"] = pure help
    handle ws = dispatch ws

-- | Reject an unknown command or a bad argument list.
invalid :: IO a
invalid = throwErr "unknown command or arguments (try help)"

-- | Parse an integer argument without wrapping out-of-range values.
readBounded :: forall a. (Bounded a, Integral a) => String -> Maybe a
readBounded s = do
  n <- readMaybe @Integer s
  if n >= toInteger (minBound @a) && n <= toInteger (maxBound @a)
    then Just (fromInteger n)
    else Nothing
