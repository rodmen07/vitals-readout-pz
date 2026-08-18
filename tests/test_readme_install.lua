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
-- Scope note, two anchors deep. The assertions search ONLY the "## Install"
-- section, never the whole README: the same tokens legitimately appear
-- elsewhere in other roles (the Layout tree names 42/ and common/,
-- Development names the destination path), so a whole-file search would stay
-- green with the install steps deleted. And WITHIN the section, the payload
-- assertions read only the bullet list — the section's own update paragraph
-- names `42\` and `common\` again in a different role (what to delete
-- first), so presence-in-SECTION is satisfied even with the copy list
-- gutted. Observed, not hypothesised: deleting the `common\` bullet left a
-- section-scoped guard green on its first control run. Only the bullets
-- carry the copy claim, so only the bullets are the anchor.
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

        -- The payload, from the Copy-Item lines. Extraction has to span BOTH
        -- shapes deploy.ps1 really uses: an inline (Join-Path $SrcDir "x")
        -- argument, and a variable bound to Join-Path on an earlier line and
        -- passed to Copy-Item afterwards (common and poster.png ship that
        -- way, behind a Test-Path, with the Copy-Item mid-line after the
        -- `if`). A first draft derived only the inline shape and read 2 of 4
        -- items off the live file; the two-direction set check below caught
        -- it. SEPARATELY assert every Copy-Item parsed — "found nothing" and
        -- "could not read what is there" must never look alike.
        local items, copyLines = {}, 0
        local vars = {} -- $name -> payload item, from Join-Path assignments
        for line in deploy:gmatch("[^\n]+") do
            local v, boundItem = line:match(
                '%$(%w+)%s*=%s*Join%-Path%s+%$SrcDir%s+"([^"]+)"')
            if v then vars[v] = boundItem end
            if line:find("Copy%-Item") then
                copyLines = copyLines + 1
                local item = line:match(
                    'Copy%-Item.-Join%-Path%s+%$SrcDir%s+"([^"]+)"')
                if not item then
                    for name, bound in pairs(vars) do
                        if line:match("Copy%-Item.-%$" .. name .. "%f[%W]") then
                            item = bound
                            break
                        end
                    end
                end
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

        -- The claim region: the bullet list of items to copy. Each bullet is
        -- a line of the form "- `<item>`" with an optional trailing slash
        -- (backtick-delimited, as the README spells paths; a bare "42" would
        -- also match "Build 42" and "42.20.2").
        local bullets = {}
        for line in section:gmatch("[^\n]+") do
            local b = line:match("^%s*%-%s+`([^`]+)`%s*$")
            if b then bullets[#bullets + 1] = (b:gsub("[/\\]+$", "")) end
        end
        H.it("the install section has a copy list to check", function()
            H.assertTrue(#bullets > 0,
                "no '- `<item>`' bullets found in the install section")
        end)

        local function asSet(list)
            local s = {}
            for _, v in ipairs(list) do s[v] = true end
            return s
        end
        local function missingFrom(list, s)
            local out = {}
            for _, v in ipairs(list) do
                if not s[v] then out[#out + 1] = v end
            end
            return table.concat(out, ", ")
        end
        local bulletSet, itemSet = asSet(bullets), asSet(items)

        H.it("every deploy.ps1 payload item is in the copy list", function()
            local m = missingFrom(items, bulletSet)
            H.assertTrue(m == "", "deploy.ps1 copies { "
                .. table.concat(items, ", ") .. " } but the README's list is { "
                .. table.concat(bullets, ", ") .. " }; missing: " .. m)
        end)
        H.it("every copy-list bullet is something deploy.ps1 copies", function()
            local m = missingFrom(bullets, itemSet)
            H.assertTrue(m == "", "the README tells the reader to copy { "
                .. table.concat(bullets, ", ") .. " } but deploy.ps1 ships { "
                .. table.concat(items, ", ") .. " }; not shipped: " .. m)
        end)

        -- The companion pin for the anchor choice (see the header comment):
        -- bullet-anchoring is load-bearing only while the section genuinely
        -- names a payload item OUTSIDE the copy list, which is what blinds a
        -- section-wide search. Pin that duplication. If this ever fails, the
        -- update paragraph stopped naming `common`; re-scope consciously
        -- rather than letting the next edit quietly widen the anchor back.
        H.it("the section still names `common` outside the copy list", function()
            local rest = section:gsub("[^\n]+", function(line)
                return line:match("^%s*%-%s+`[^`]+`%s*$") and "" or line
            end)
            H.assertTrue(rest:find("`common", 1, true) ~= nil,
                "no non-bullet `common` mention -- the duplication that "
                .. "justifies bullet-anchoring is gone")
        end)
    end)
end
