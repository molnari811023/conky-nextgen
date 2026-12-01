--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[[[
lua/github/data.lua — Conky text getters & chart-ready series builders for GitHub telemetry
]]--

--{{{
-- ## GitHub Data
--
-- High-level getters for repository stats, 14-day clones/views series, and
-- top referrers. Designed for both `${lua conky_github_*}` text bindings and
-- generic chart drawers (`barchart.lua`).
--}}}

local function repo_or_empty(sel)
    return github_get_repo(sel) or {}
end

function conky_github_repo_count()
    return tostring(#github_get_repos())
end

function conky_github_repo_slug(sel)
    return tostring(repo_or_empty(sel).repo or "—")
end

function conky_github_repo_name(sel)
    return tostring(repo_or_empty(sel).name or "—")
end

function conky_github_stars(sel)
    return tostring(repo_or_empty(sel).stars or 0)
end

function conky_github_forks(sel)
    return tostring(repo_or_empty(sel).forks or 0)
end

function conky_github_watchers(sel)
    return tostring(repo_or_empty(sel).watchers or 0)
end

function conky_github_issues(sel)
    return tostring(repo_or_empty(sel).open_issues or 0)
end

function conky_github_traffic_ok(sel)
    return repo_or_empty(sel).traffic_ok == true
end

function conky_github_clones_total(sel)
    local c = repo_or_empty(sel).clones_14d
    return tostring(c and c.count or 0)
end

function conky_github_clones_uniques(sel)
    local c = repo_or_empty(sel).clones_14d
    return tostring(c and c.uniques or 0)
end

function conky_github_views_total(sel)
    local v = repo_or_empty(sel).views_14d
    return tostring(v and v.count or 0)
end

function conky_github_views_uniques(sel)
    local v = repo_or_empty(sel).views_14d
    return tostring(v and v.uniques or 0)
end

function conky_github_referrer(sel, idx)
    local refs = repo_or_empty(sel).referrers or {}
    local r = refs[tonumber(idx) or 1]
    return r and tostring(r.referrer or "") or ""
end

function conky_github_referrer_count(sel, idx)
    local refs = repo_or_empty(sel).referrers or {}
    local r = refs[tonumber(idx) or 1]
    return r and tostring(r.count or 0) or "0"
end

-- Build 14-bar single series: { { label="11/30", value=45, uniques=23, iso="2026-11-30" }, ... }
local function build_daily_bars(daily, use_uniques)
    local out = {}
    for _, d in ipairs(daily or {}) do
        local val = use_uniques and (tonumber(d.uniques) or 0) or (tonumber(d.count) or 0)
        out[#out + 1] = {
            label = d.date or "",
            iso = d.iso or "",
            value = val,
            count = tonumber(d.count) or 0,
            uniques = tonumber(d.uniques) or 0,
        }
    end
    return out
end

function github_clones_bars(sel, use_uniques)
    local r = repo_or_empty(sel)
    local daily = r.clones_14d and r.clones_14d.daily or {}
    return build_daily_bars(daily, use_uniques)
end

function github_views_bars(sel, use_uniques)
    local r = repo_or_empty(sel)
    local daily = r.views_14d and r.views_14d.daily or {}
    return build_daily_bars(daily, use_uniques)
end

-- Build 14-day clustered pairs: { { label="11/30", values={ clones, views } }, ... }
function github_traffic_clusters(sel)
    local r = repo_or_empty(sel)
    local c_daily = r.clones_14d and r.clones_14d.daily or {}
    local v_daily = r.views_14d and r.views_14d.daily or {}
    local n = math.max(#c_daily, #v_daily)
    local out = {}
    for i = 1, n do
        local cd = c_daily[i] or {}
        local vd = v_daily[i] or {}
        out[#out + 1] = {
            label = cd.date or vd.date or "",
            iso = cd.iso or vd.iso or "",
            values = { tonumber(cd.count) or 0, tonumber(vd.count) or 0 },
        }
    end
    return out
end

-- Build 14-day clustered pairs for total vs unique clones
function github_clones_uniques_clusters(sel)
    local r = repo_or_empty(sel)
    local c_daily = r.clones_14d and r.clones_14d.daily or {}
    local out = {}
    for _, cd in ipairs(c_daily) do
        out[#out + 1] = {
            label = cd.date or "",
            iso = cd.iso or "",
            values = { tonumber(cd.count) or 0, tonumber(cd.uniques) or 0 },
        }
    end
    return out
end
