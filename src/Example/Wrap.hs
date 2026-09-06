{-# LANGUAGE UndecidableInstances #-}
{-# OPTIONS_GHC -Wno-orphans #-}
-- Orphans by design: the two 'HasWorld' instances say where the world lives, and
-- that is the wrapper's job, not the DSL's.
-- | The thin wrapper that makes a subset of the World DSL REPL-able:
-- a sub-vocabulary, a parser, a renderer. Nothing in Example.World changes.
module Example.Wrap (Console (..), inject) where

import Control.Monad.State
import Data.List (isSuffixOf)
import Example.World
import Repl.Core
import Repl.IO (throwErr)
import Repl.Print
import Repl.Pure (PureM (..), Sess (..))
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

-- Two homes for the world: the pure harness and a real stack over IO.
-- The DSL states what it needs; the wrapper says where it lives.

instance HasWorld (PureM i o World) where
  getWorld   = PureM (gets server)
  putWorld w = PureM (modify (\s -> s { server = w }))
  failWith   = PureM . lift . Left

instance MonadIO m => HasWorld (StateT World m) where
  getWorld = get
  putWorld = put
  failWith = throwErr

-- | A line ending in a backslash continues on the next line.
instance Parse String Console where
  parse [] = Incomplete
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
