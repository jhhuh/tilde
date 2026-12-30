-- | 'Raw' yields one chunk. 'Read' gathers chunks until the parser
-- reaches a verdict or the input ends.
module Tilde.Read
  ( Raw (..), PromptKind (..)
  , Parse (..), ParseResult (..)
  , Read (..), ReadResult (..), parseChunks
  ) where

import Prelude hiding (Read)
import Tilde.Core

-- | The primitive: one chunk of input, shown with the given prompt. 'Nothing' is EOF.
data Raw i r where
  Raw :: PromptKind -> Raw i (Maybe i)

data PromptKind = Fresh | Continue
  deriving (Eq, Show)

-- | The parser's verdict on the chunks accumulated so far.
data ParseResult cmd = Incomplete | Invalid | QuitCmd | Complete (Some cmd)

class Parse i cmd where
  parse :: [i] -> ParseResult cmd

-- | Read a command or report why reading stopped.
data Read i cmd r where
  Read :: Read i cmd (ReadResult i cmd)

data ReadResult i cmd = EOF | NoParse [i] | QuitRead | Parsed (Some cmd)

-- | Parse the chunks supplied so far. 'Nothing' asks for another chunk.
parseChunks :: Parse i cmd => [i] -> Maybe (ReadResult i cmd)
parseChunks chunks = case parse chunks of
  Incomplete -> Nothing
  Invalid    -> Just (NoParse chunks)
  QuitCmd    -> Just QuitRead
  Complete s -> Just (Parsed s)

-- | Provided once for every input type, vocabulary and monad.
-- The accumulation buffer is local to one 'Read'; the monad carries no reader state.
instance (Interp (Raw i) m, Parse i cmd) => Interp (Read i cmd) m where
  interp Read = go []
    where
      go acc = do
        chunk <- interp (Raw (if null acc then Fresh else Continue))
        case chunk of
          Nothing -> pure (if null acc then EOF else NoParse acc)
          Just c ->
            let acc' = acc ++ [c]
            in maybe (go acc') pure (parseChunks acc')
