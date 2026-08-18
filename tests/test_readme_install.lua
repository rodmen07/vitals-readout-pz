-- tests/test_readme_install.lua — the README's install steps vs deploy.ps1.
--
-- Two artifacts must agree: deploy.ps1 defines what a correct install IS (the
-- destination folder under %USERPROFILE% and the payload items it copies), and
-- the README's "## Install" section tells a human to build the same tree by
-- hand. Nothing else holds them together — a payload item added to deploy.ps1,
-- or the mods folder moving, would silently strand the public instructions.
-- So this reads BOTH sources fresh on every run: a drift guard, not a
-- one-time reconciliation.
--
-- Scope note: the assertions search ONLY the "## Install" section, never the
-- whole README. The same tokens legitimately appear elsewhere in other roles
-- (the Layout tree names 42/ and common/, Development names the destination
-- path), so a whole-file search would stay green with the install steps
-- deleted — exactly the blindness the narrow anchor removes.
--
-- What this deliberately does NOT prove: that the prose semantics are right
-- (replace-not-merge, delete-first on update), or that the steps produce a
-- correct tree. That was proven when the section shipped, by executing the
-- steps literally into a scratch directory and diffing the result against
-- deploy.ps1's output. A token guard cannot see meaning; it catches the drift
-- class (renamed or added payload, moved destination) and nothing more.

return function(H, root)
    local function slurp(path)
        local fh = io.open(path, "r")
        if not fh then return nil end
        local s = fh:read("*a")
        fh:close()
        return s
    end

    -- "Zomboid\mods\vitals_readout" (PowerShell) and the same path with
    -- forward slashes (README prose) must compare equal.
    local function norm(s) return (s:gsub("\\", "/")) end

    local deploy = slurp(root .. "/deploy.ps1")
    local readme = slurp(root .. "/README.md")

    H.describe("README install section vs deploy.ps1", function()
        H.it("deploy.ps1 is readable", function()
            H.assertTrue(deploy ~= nil, "could not read deploy.ps1")
        end)
        H.it("README.md is readable", function()
            H.assertTrue(readme ~= nil, "could not read README.md")
        end)
        if not (deploy and readme) then return end

        -- The destination, from the one line that defines it.
        local destTail =
            deploy:match('Join%-Path%s+%$env:USERPROFILE%s+"([^"]+)"')
        H.it("deploy.ps1's destination line parsed", function()
            H.assertTrue(destTail ~= nil,
                'no Join-Path $env:USERPROFILE "..." line found in deploy.ps1')
        end)

        -- The payload, from the Copy-Item lines: each ships a source item it
        -- names as (Join-Path $SrcDir "<item>"). Collect the items, and
        -- SEPARATELY assert every Copy-Item line parsed that way — "found
        -- nothing" and "could not read what is there" must never look alike.
        local items, copyLines = {}, 0
        for line in deploy:gmatch("[^\n]+") do
            if line:match("^%s*Copy%-Item") then
                copyLines = copyLines + 1
                local item = line:match('Join%-Path%s+%$SrcDir%s+"([^"]+)"')
                if item then items[#items + 1] = item end
            end
        end
        H.it("every Copy-Item line names its item readably", function()
            H.assertEquals(#items, copyLines,
                "payload items parsed vs Copy-Item lines present")
        end)
        H.it("deploy.ps1 copies at least one item", function()
            H.assertTrue(#items > 0, "extracted no payload items")
        end)

        -- The README's install section: from the "## Install" heading to the
        -- next same-level heading (or end of file, if it ever moves last).
        local section = readme:match("\n## Install%s*\n(.-)\n## ")
            or readme:match("\n## Install%s*\n(.*)$")
        H.it("README has an '## Install' section", function()
            H.assertTrue(section ~= nil, "no '## Install' heading found")
        end)
        if not section then return end

        H.it("install section names deploy.ps1's destination", function()
            if destTail == nil then
                error("destination line unparsed (see the case above)")
            end
            H.assertTrue(
                norm(section):find(norm(destTail), 1, true) ~= nil,
                "install section does not name '" .. destTail .. "'")
        end)

        for _, item in ipairs(items) do
            H.it("install section says to copy `" .. item .. "`", function()
                -- Backtick-delimited with an optional trailing slash, as the
                -- README spells paths; a bare "42" would also match "Build 42"
                -- and "42.20.2".
                local found = section:find("`" .. item .. "\\`", 1, true)
                    or section:find("`" .. item .. "/`", 1, true)
                    or section:find("`" .. item .. "`", 1, true)
                H.assertTrue(found ~= nil,
                    "install section does not name `" .. item .. "`")
            end)
        end
    end)
end
