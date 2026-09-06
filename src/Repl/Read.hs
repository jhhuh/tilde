-- | R: reading is layered. 'Raw' yields one chunk; 'Read' accumulates chunks until
-- the parser is satisfied. Multiline input lives entirely here.
module Repl.Read
  ( Raw (..), PromptKind (..)
  , Parse (..), ParseResult (..)
  , Read (..), ReadResult (..)
  ) where

import Prelude hiding (Read)
import Repl.Core

-- | The primitive: one chunk of input, shown with the given prompt. 'Nothing' is EOF.
data Raw i r where
  Raw :: PromptKind -> Raw i (Maybe i)

data PromptKind = Fresh | Continue
  deriving (Eq, Show)

-- | The parser's verdict on the chunks accumulated so far.
data ParseResult cmd = Incomplete | Invalid | QuitCmd | Complete (Some cmd)

class Parse i cmd where
  parse :: [i] -> ParseResult cmd

-- | R proper: obtain a command, or report why not.
data Read i cmd r where
  Read :: Read i cmd (ReadResult i cmd)

data ReadResult i cmd = EOF | NoParse [i] | QuitRead | Parsed (Some cmd)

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
            in case parse acc' of
                 Incomplete -> go acc'
                 Invalid    -> pure (NoParse acc')
                 QuitCmd    -> pure QuitRead
                 Complete s -> pure (Parsed s)
