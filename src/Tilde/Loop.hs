{-# LANGUAGE AllowAmbiguousTypes #-}
module Tilde.Loop (repl, runCommand, runLine) where

import Prelude hiding (Read)
import Tilde.Core
import Tilde.Print
import Tilde.Read

-- | Handle one completed read. An event loop can supply it without reading stdin.
-- Nothing means silent EOF. Bye asks the frontend to stop.
runCommand :: Monad n => Endpoint s cmd n -> ReadResult i cmd
           -> n (Maybe (Response i (Resp cmd)))
runCommand _ EOF = pure Nothing
runCommand _ QuitRead = pure (Just Bye)
runCommand _ (NoParse ls) = pure (Just (Unparsed ls))
runCommand ep (Parsed (Some c)) = submit ep c >>= \case
  Left ServerExited -> pure (Just Bye)
  Left (CommandError e) -> pure (Just (Failed e))
  Right a -> pure (Just (Answer (Resp c a)))

-- | Submit a complete line from an editor. There is no continuation prompt,
-- so incomplete input counts as unparsed. The caller displays the response.
runLine :: forall cmd n s. (Monad n, Parse String cmd, Render String cmd)
        => Endpoint s cmd n -> String -> n (Response String String)
runLine ep line = do
  reply <- maybe (pure Nothing) (runCommand ep) (parseChunks [line])
  pure (maybe (Unparsed [line]) (fmap render) reply)

-- | Read, submit and print until EOF or 'Bye'.
repl :: forall i cmd n s. (Interp (Read i cmd) n, Interp (Print i cmd) n)
     => Endpoint s cmd n -> n ()
repl ep = loop
  where
    loop = interp (Read :: Read i cmd (ReadResult i cmd)) >>= runCommand ep >>= \case
      Nothing -> pure ()
      Just r -> do
        interp (Print r)
        case r of
          Bye -> pure ()
          _ -> loop
