//! The look of Zen, the same for every theme: the two stylesheets the theme engine writes after
//! the colours of the theme and the measures of browser.toml (adapters::zen_chrome and
//! adapters::zen_content), which they use by the names `--strix-<name>`. They are read in when
//! the engine is built: Zen takes its look in no other form than as one file of text each.

/// For the window of Zen: sidebar, toolbars, tabs, address bar, menus, and its other windows
pub const CHROME: &str = concat!(
    include_str!("zen/tokens.css"),
    include_str!("zen/window.css"),
    include_str!("zen/sidebar.css"),
    include_str!("zen/address.css"),
    include_str!("zen/panels.css"),
    include_str!("zen/windows.css"),
);

/// For the pages of the browser itself: new tab, settings, extensions, errors
pub const CONTENT: &str = concat!(
    include_str!("zen/tokens.css"),
    include_str!("zen/pages.css"),
);
