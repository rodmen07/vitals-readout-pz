-- tests/test_rates.lua
-- Slope fitting and ETA arithmetic, driven with synthetic ramps.

return function(H)
    local describe, it = H.describe, H.it
    local assertNear, assertNil, assertEquals = H.assertNear, H.assertNil, H.assertEquals
    local R = VitalsReadout_Rates
    local C = VitalsReadout_Constants

    describe("Rates.slope", function()
        it("recovers the slope of a clean ramp", function()
            R.reset()
            -- v = 10 * h, sampled every 0.1 game hours.
            for i = 0, 5 do R.push("x", i * 0.1, i * 1.0) end
            assertNear(R.slope("x"), 10, 1e-9)
        end)

        it("recovers a negative slope", function()
            R.reset()
            for i = 0, 5 do R.push("x", i * 0.1, 100 - i * 2.0) end
            assertNear(R.slope("x"), -20, 1e-9)
        end)

        it("fits through step noise rather than following it", function()
            R.reset()
            -- A staircase that advances 1.0 every 0.2h, sampled twice as often:
            -- an endpoint difference would read 0 or 10 depending on where the
            -- window landed. The fit should land near the true average of 5/h.
            local steps = { 0, 0, 1, 1, 2, 2, 3, 3, 4, 4 }
            for i = 1, #steps do R.push("x", (i - 1) * 0.1, steps[i]) end
            local s = R.slope("x")
            assertNear(s, 5, 0.6)
        end)

        it("returns nil below the minimum sample count", function()
            R.reset()
            for i = 1, C.RATE_MIN_SAMPLES - 1 do R.push("x", i * 0.1, i) end
            assertNil(R.slope("x"))
        end)

        it("returns nil when the samples span too little game time", function()
            R.reset()
            -- Plenty of samples, but crammed into far less than the minimum
            -- span: a slope from these would be jitter amplified by 1/dt.
            for i = 0, 9 do R.push("x", i * 0.0001, i) end
            assertNil(R.slope("x"))
        end)

        it("returns nil for an unknown id", function()
            R.reset()
            assertNil(R.slope("never-pushed"))
        end)

        it("evicts samples older than the averaging window", function()
            R.reset()
            -- Two hours of samples with a 1.0h window: the early half must go.
            for i = 0, 20 do R.push("x", i * 0.1, i) end
            local kept = R.sampleCount("x")
            assertEquals(kept <= 12, true, "expected roughly one window of samples")
            assertEquals(kept >= 9, true, "expected the window to stay populated")
        end)

        it("drops the series when the world clock goes backwards", function()
            R.reset()
            for i = 0, 5 do R.push("x", i * 0.1, i) end
            R.push("x", 0.0, 99)      -- loaded an earlier save
            assertEquals(R.sampleCount("x"), 1)
            assertNil(R.slope("x"))
        end)

        it("ignores malformed pushes", function()
            R.reset()
            R.push(nil, 1, 1)
            R.push("x", nil, 1)
            R.push("x", 1, nil)
            assertEquals(R.sampleCount("x"), 0)
        end)

        it("stays accurate deep into a long save", function()
            R.reset()
            -- getWorldAgeHours() is in the thousands after a few in-game
            -- months; the fit subtracts the first sample's time precisely so
            -- that squaring x does not eat the precision the slope needs.
            local base = 8760
            for i = 0, 9 do R.push("x", base + i * 0.1, 50 + i * 0.3) end
            assertNear(R.slope("x"), 3, 1e-6)
        end)
    end)

    describe("Rates.eta", function()
        it("reports hours to the upper bound when rising", function()
            local h, bound = R.eta(0.5, 0.1, 0, 1)
            assertNear(h, 5)
            assertEquals(bound, 1)
        end)

        it("reports hours to the lower bound when falling", function()
            local h, bound = R.eta(0.5, -0.25, 0, 1)
            assertNear(h, 2)
            assertEquals(bound, 0)
        end)

        it("is nil when the rate is too flat to mean anything", function()
            -- 0.0001/h over a 0..1 range is 0.01 %/h, under RATE_EPSILON.
            assertNil(R.eta(0.5, 0.0001, 0, 1))
        end)

        it("applies the flatness threshold as percent of range, not raw units",
            function()
                -- The same 0.01 %/h on a 0..100 stat is a raw rate of 0.01,
                -- 100x the number above. A raw-unit threshold would treat these
                -- two identical situations differently.
                assertNil(R.eta(50, 0.01, 0, 100))
            end)

        it("is nil for arrivals beyond the horizon", function()
            -- 0.1 %/h clears the flatness test but arrives in 1000h.
            assertNil(R.eta(0, 0.001, 0, 1))
        end)

        it("is nil once the bound is already reached", function()
            assertNil(R.eta(1.0, 0.1, 0, 1))
        end)

        it("is nil without a rate or a usable range", function()
            assertNil(R.eta(0.5, nil, 0, 1))
            assertNil(R.eta(0.5, 0.1, 1, 1))
            assertNil(R.eta(0.5, 0.1, nil, nil))
        end)
    end)
end
