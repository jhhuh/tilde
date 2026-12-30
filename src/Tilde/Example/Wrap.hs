{-# LANGUAGE UndecidableInstances #-}
{-# OPTIONS_GHC -Wno-orphans #-}
-- Orphans by design: the two 'HasWorld' instances say where the world lives, and
-- that is the wrapper's job, not the DSL's.
-- | Expose selected World commands through a parser and renderer.
module Tilde.Example.Wrap (Console (..), inject) where

import Control.Monad.State
import Data.List (isSuffixOf)
import Tilde.Core
import Tilde.Example.World
import Tilde.IO (throwErr)
import Tilde.Print
import Tilde.Pure (PureM (..), Sess (..))
import Tilde.Read (Parse (..), ParseResult (..))

-- | Exposed at the console: look and take only. No Move, no Tick.
data Console r where
  CLook :: Console String
  CTake :: String -> Console ()

inject :: Console r -> Cmd r
inject CLook      = Look
inject (CTake it) = Take it

-- | Reuse the host's interpreter for each console command.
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
