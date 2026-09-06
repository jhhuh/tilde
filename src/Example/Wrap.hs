{-# LANGUAGE UndecidableInstances #-}
-- | The thin wrapper that makes a subset of the World DSL REPL-able:
-- a sub-vocabulary, a parser, a renderer. Nothing in Example.World changes.
module Example.Wrap (Console (..), inject) where

import Data.List (isSuffixOf)
import Example.World
import Repl.Core
import Repl.Print
import Repl.Read (Parse (..), ParseResult (..))

-- | Exposed at the console: look and take only. No Move, no Tick.
data Console r where
  CLook :: Console String
  CTake :: String -> Console ()

inject :: Console r -> Cmd r
inject CLook      = Look
inject (CTake it) = Take it

-- | Server-side exposure: wherever Cmd is interpreted, so is Console (spec §3.6).
instance (Monad m, Interp Cmd m) => Interp Console m where
  interp = interp . inject

-- | A line ending in a backslash continues on the next line.
instance Parse String Console where
  parse ls
    | "\\" `isSuffixOf` last ls = Incomplete
    | otherwise = case words (concatMap strip ls) of
        ["look"]     -> Complete (Some CLook)
        ["take", it] -> Complete (Some (CTake it))
        [":quit"]    -> QuitCmd
        _            -> Invalid
    where strip l = (if "\\" `isSuffixOf` l then init l else l) ++ " "

instance Render String Console where
  render (Resp CLook s)       = s
  render (Resp (CTake it) ()) = "took " ++ it
