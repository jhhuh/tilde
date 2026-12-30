module ReadSpec (tests) where

import Control.Monad.State
import Data.List (isSuffixOf)
import Prelude hiding (Read)
import Check
import Tilde.Core
import Tilde.Read

-- A toy input source: a list of lines, recording which prompts were shown.
newtype Feed a = Feed (State ([String], [PromptKind]) a)
  deriving (Functor, Applicative, Monad)

instance Interp (Raw String) Feed where
  interp (Raw k) = Feed $ state $ \(ls, ps) -> case ls of
    []       -> (Nothing, (ls, ps ++ [k]))
    (x : xs) -> (Just x, (xs, ps ++ [k]))

data Toy r where
  Say :: String -> Toy ()

-- A line ending in a backslash continues on the next line.
instance Parse String Toy where
  parse ls
    | "\\" `isSuffixOf` last ls = Incomplete
    | otherwise = case words (concatMap strip ls) of
        ("say" : ws) -> Complete (Some (Say (unwords ws)))
        ["quit"]     -> QuitCmd
        _            -> Invalid
    where strip l = (if "\\" `isSuffixOf` l then init l else l) ++ " "

summary :: ReadResult String Toy -> String
summary EOF                    = "eof"
summary (NoParse ls)           = "noparse:" ++ show ls
summary QuitRead               = "quit"
summary (Parsed (Some (Say s))) = "say:" ++ s

readOnce :: [String] -> (String, [String], [PromptKind])
readOnce ls =
  let Feed m = interp (Read :: Read String Toy (ReadResult String Toy))
      (r, (rest, ps)) = runState m (ls, [])
  in (summary r, rest, ps)

tests :: [IO Bool]
tests =
  [ check "single line parses" ("say:hi", ["next"], [Fresh]) (readOnce ["say hi", "next"])
  , check "multiline accumulates with a continuation prompt"
      ("say:hi there", [], [Fresh, Continue]) (readOnce ["say \\", "hi there"])
  , check "invalid input is reported with the whole span"
      ("noparse:[\"bogus \\\\\",\"???\"]", [], [Fresh, Continue]) (readOnce ["bogus \\", "???"])
  , check "EOF mid-command reports the partial span"
      ("noparse:[\"say \\\\\"]", [], [Fresh, Continue]) (readOnce ["say \\"])
  , check "EOF on a fresh prompt is EOF" ("eof", [], [Fresh]) (readOnce [])
  , check "quit is a reader verdict" ("quit", [], [Fresh]) (readOnce ["quit"])
  ]
