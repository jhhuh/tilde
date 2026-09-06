{-# LANGUAGE AllowAmbiguousTypes #-}
-- | L: the loop. The only REPL-specific term in the design.
module Repl.Loop (repl) where

import Prelude hiding (Read)
import Repl.Core
import Repl.Print
import Repl.Read

-- | Read, submit, print, repeat. @i@ is not fixed by the arguments; apply it
-- explicitly: @repl \@String ep@.
repl :: forall i cmd n s. (Interp (Read i cmd) n, Interp (Print i cmd) n)
     => Endpoint s cmd n -> n ()
repl ep = loop
  where
    out :: Response i (Resp cmd) -> n ()
    out = interp . Print

    loop :: n ()
    loop = do
      r <- interp (Read :: Read i cmd (ReadResult i cmd))
      case r of
        EOF             -> pure ()
        QuitRead        -> out Bye
        NoParse ls      -> out (Unparsed ls) >> loop
        Parsed (Some c) -> do
          res <- submit ep c
          case res of
            -- Err is a String, so this is a convention, not a type-level distinction.
            Left e | e == serverExited -> out Bye
            _ -> out (either Failed (Answer . Resp c) res) >> loop
