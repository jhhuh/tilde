{-# LANGUAGE TemplateHaskell #-}
{-# OPTIONS_GHC -fplugin Test.Inspection.Plugin #-}
module Signal where

import App.Signal
import Tilde.Core (Client)
import Tilde.Signal (Call, around)
import Test.Inspection

-- Compare the specialized host to the pre-instrumentation formula.
plain, original :: Body -> Double
plain = plainVelocity
original body = 10 + multiplier body * fromIntegral (steps body)

-- An existing IO caller should pay only the cost of its original pure return.
ordinaryIO, uninstrumentedIO :: Body -> IO Double
ordinaryIO = velocity
uninstrumentedIO body = pure (10 + multiplier body * fromIntegral (steps body))

-- In a live session, compare the empty instance against omitting that site.
mixed, onlyImpulse :: Body -> Client Call Double
mixed = velocity
onlyImpulse body = do
  delta <- around @Impulse (steps body) (\n -> impulse body { steps = n })
  pure (10 + delta)

inspect $ 'plain === 'original
inspect $ hasNoTypeClasses 'plain
inspect $ 'plain `hasNoType` ''Client
inspect $ 'plain `hasNoType` ''Call
inspect $ 'ordinaryIO === 'uninstrumentedIO
inspect $ 'mixed === 'onlyImpulse
