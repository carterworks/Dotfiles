hl.layer_rule({
    name = "instant-vicinae",
    match = { namespace = "^vicinae$" },
    no_anim = true,
})

hl.window_rule({
    name = "kde-utility-dialogs",
    match = { class = "^(org.kde.systemsettings|systemsettings|org.kde.polkit-kde-authentication-agent-1|org.kde.kwalletd6|org.kde.kdeconnect.app)$" },
    float = true,
})

hl.window_rule({
    name = "picture-in-picture",
    match = { title = "^(Picture-in-Picture|Picture in picture)$" },
    float = true,
    pin = true,
})

local function is_zen(w)
    return w.class:match("^zen") ~= nil
end

local zen_popup_titles = {
    "^Extension:",                 -- extension panels, for example Bitwarden
    "^Sign in %- Google Accounts", -- the "Sign in with Google" flow
}

hl.on("window.title", function(w)
    if not is_zen(w) then return end

    local sibling = false
    for _, other in ipairs(hl.get_windows()) do
        if other.address ~= w.address and is_zen(other) then
            sibling = true
            break
        end
    end
    if not sibling then return end

    for _, pattern in ipairs(zen_popup_titles) do
        if w.title:match(pattern) then
            hl.dispatch(hl.dsp.window.float({ action = "set", window = w }))
            return
        end
    end
end)
