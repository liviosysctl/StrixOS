// From the colours of the plate (tokens.json of the theme engine) to the colour theme and the file signs of the
// editor. Run by itself it writes them once (the start command does so before the window opens); the extension runs
// it again whenever the plate changes. The editor watches the files and takes them over without a restart.
//   node theme.js TOKENS.json OUTFOLDER
"use strict";
const fs = require("fs");
const path = require("path");
const { fileSigns } = require("./signs.js");

const parts = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16));
const two = n => Math.round(Math.max(0, Math.min(255, n))).toString(16).padStart(2, "0");
/** b mixed into a: 0 is a, 1 is b */
const mix = (a, b, t) => { const p = parts(a), q = parts(b); return "#" + p.map((v, i) => two(v + (q[i] - v) * t)).join(""); };
const alpha = (hex, a) => hex.slice(0, 7) + two(a * 255);
const brightness = hex => { const [r, g, b] = parts(hex).map(v => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
const contrast = (a, b) => { const x = brightness(a), y = brightness(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };
/** The colour, taken towards the text until it can be read on the ground */
const readable = (hex, ground, text, least = 4.5) => { let out = hex; for (let t = 0; contrast(out, ground) < least && t < 1; t += 0.08) out = mix(hex, text, t); return out; };

/** The names the design system uses, each filled even where a theme from outside lacks it */
function palette(tokens) {
    const c = tokens.colors, term = tokens.terminal || {};
    const pick = (...names) => c[names.find(n => c[n])];
    const light = tokens.appearance === "light";
    const ansi = n => (term.palette || [])[n] || c.text;
    const p = {
        light, ansi,
        bg: c.background, surface: c.surface, raised: pick("surface-raised", "surface"), sunken: pick("surface-sunken", "background"),
        border: c.border, strong: pick("border-strong", "text-muted"),
        text: c.text, muted: c["text-muted"], faint: pick("text-faint", "text-muted"),
        accent: c.accent, accentText: pick("accent-text", "accent"), accentSoft: pick("accent-soft", "surface"), onAccent: c["on-accent"],
        focus: c.focus, second: pick("second-text", "info", "focus"),
        alert: pick("alert", "error"), alertText: pick("alert-text", "error"), error: c.error, warning: c.warning,
        success: pick("success", "accent"), info: pick("info", "focus"), onLight: pick("on-light", "on-accent"),
        hours: { day: pick("light-day", "text"), low: pick("light-low", "warning"), dusk: pick("light-dusk", "warning"), moon: pick("light-moon", "text"), stars: pick("light-stars", "text") },
        ground: term.background || c.background, ink: term.foreground || c.text, cursor: term.cursor || c.accent, selection: term.selection || c["accent-soft"],
    };
    // What is chosen or on is lit: the light of the moon, further into the colour of the picture (LightFall.glow)
    p.glow = mix(mix(p.hours.moon, p.accentText, 0.34), p.accentText, 0.6);
    return p;
}

function workbench(p) {
    const none = "#00000000";
    const row = alpha(p.text, 0.035), chosen = alpha(p.text, 0.08), field = alpha(p.text, 0.05), line = alpha(p.text, 0.09);
    const code = p.ground, sheet = p.surface, card = mix(code, p.text, 0.05);
    const read = (hex, ground = code) => readable(hex, ground, p.text);
    return {
        // The tokens themselves, for strix.css
        "strix.background": p.bg, "strix.surface": p.surface, "strix.raised": p.raised, "strix.sunken": p.sunken, "strix.border": p.border,
        "strix.borderStrong": p.strong, "strix.text": p.text, "strix.muted": p.muted, "strix.faint": p.faint, "strix.accent": p.accent,
        "strix.accentText": p.accentText, "strix.accentSoft": p.accentSoft, "strix.onAccent": p.onAccent, "strix.focus": p.focus,
        "strix.second": p.second, "strix.alert": p.alert, "strix.alertText": p.alertText, "strix.error": p.error, "strix.warning": p.warning,
        "strix.success": p.success, "strix.glow": p.glow, "strix.onLight": p.onLight, "strix.ground": p.ground,
        "strix.lightDay": p.hours.day, "strix.lightLow": p.hours.low, "strix.lightDusk": p.hours.dusk, "strix.lightMoon": p.hours.moon, "strix.lightStars": p.hours.stars,

        "foreground": p.text, "disabledForeground": p.faint, "descriptionForeground": p.muted, "errorForeground": p.error, "icon.foreground": p.muted,
        "focusBorder": alpha(p.focus, 0.7), "selection.background": alpha(p.accentText, 0.3), "widget.border": line, "widget.shadow": alpha("#000000", p.light ? 0.16 : 0.5),
        "textLink.foreground": p.accentText, "textLink.activeForeground": p.text, "textSeparator.foreground": line, "textPreformat.foreground": p.text, "textPreformat.background": field,
        "textBlockQuote.background": field, "textBlockQuote.border": p.strong, "textCodeBlock.background": field, "sash.hoverBorder": alpha(p.accentText, 0.6),
        "toolbar.hoverBackground": alpha(p.text, 0.085), "toolbar.activeBackground": alpha(p.text, 0.12),

        "surface.background": sheet, "surface.foreground": p.text, "surface.border": line,
        "modernUI.shellBackground": p.bg, "modernUI.inactiveShellBackground": p.bg, "editor.border": line, "modernPanel.border": line, "modernSash.gripForeground": none,
        "modernTab.activeBackground": chosen, "modernTab.activeForeground": p.text, "modernTab.hoverBackground": row, "modernTab.hoverForeground": p.text,
        "modernEditorTab.activeBackground": chosen, "modernEditorTab.activeForeground": p.text, "modernEditorTab.activeHoverBackground": chosen,
        "modernEditorTab.hoverBackground": row, "modernEditorTab.hoverForeground": p.text, "modernEditorTab.inactiveBackground": none,
        "modernActivityBar.background": p.sunken, "modernActivityBar.inactiveBackground": p.sunken, "modernActivityBar.border": line,
        "modernActivityBarItem.activeBackground": chosen, "modernActivityBarItem.activeForeground": p.accentText,
        "modernActivityBarItem.hoverBackground": row, "modernActivityBarItem.hoverForeground": p.text,

        "titleBar.activeBackground": p.bg, "titleBar.activeForeground": p.text, "titleBar.inactiveBackground": p.bg, "titleBar.inactiveForeground": p.muted, "titleBar.border": none,
        "commandCenter.foreground": p.muted, "commandCenter.activeForeground": p.text, "commandCenter.background": field, "commandCenter.activeBackground": alpha(p.text, 0.085),
        "commandCenter.border": none, "commandCenter.activeBorder": none, "commandCenter.inactiveForeground": p.muted, "commandCenter.inactiveBorder": none,
        "activityBar.background": p.sunken, "activityBar.foreground": p.accentText, "activityBar.inactiveForeground": p.muted, "activityBar.border": none, "activityBar.activeBorder": none,
        "activityBarBadge.background": p.accentText, "activityBarBadge.foreground": p.onLight, "activityBarTop.foreground": p.text, "activityBarTop.inactiveForeground": p.muted, "activityBarTop.activeBorder": none,
        "activityErrorBadge.background": p.alert, "activityErrorBadge.foreground": "#ffffff", "activityWarningBadge.background": p.warning, "activityWarningBadge.foreground": p.onLight,
        "sideBar.background": sheet, "sideBar.foreground": p.muted, "sideBar.border": none, "sideBarTitle.foreground": p.text, "sideBarTitle.background": none,
        "sideBarSectionHeader.background": none, "sideBarSectionHeader.foreground": p.text, "sideBarSectionHeader.border": none, "sideBarStickyScroll.background": sheet,

        "list.activeSelectionBackground": chosen, "list.activeSelectionForeground": p.text, "list.activeSelectionIconForeground": p.accentText,
        "list.inactiveSelectionBackground": chosen, "list.inactiveSelectionForeground": p.text, "list.inactiveSelectionIconForeground": p.accentText,
        "list.hoverBackground": row, "list.hoverForeground": p.text, "list.focusBackground": row, "list.focusForeground": p.text, "list.focusOutline": none, "list.focusAndSelectionOutline": none, "list.inactiveFocusOutline": none,
        "list.highlightForeground": p.accentText, "list.focusHighlightForeground": p.accentText, "list.errorForeground": p.error, "list.warningForeground": p.warning, "list.deemphasizedForeground": p.faint,
        "list.dropBackground": alpha(p.accentText, 0.14), "list.filterMatchBackground": alpha(p.accentText, 0.22), "list.filterMatchBorder": none, "list.invalidItemForeground": p.error,
        "listFilterWidget.background": p.raised, "listFilterWidget.outline": none, "listFilterWidget.noMatchesOutline": p.error,
        "tree.indentGuidesStroke": alpha(p.text, 0.18), "tree.inactiveIndentGuidesStroke": alpha(p.text, 0.09), "tree.tableColumnsBorder": line, "tree.tableOddRowsBackground": none,

        "button.background": p.glow, "button.foreground": p.onLight, "button.hoverBackground": mix(p.glow, p.text, 0.18), "button.border": none, "button.separator": alpha(p.onLight, 0.25),
        "button.secondaryBackground": field, "button.secondaryForeground": p.text, "button.secondaryHoverBackground": alpha(p.text, 0.085), "button.secondaryBorder": none,
        "checkbox.background": field, "checkbox.foreground": p.accentText, "checkbox.border": alpha(p.text, 0.22), "checkbox.selectBackground": field, "checkbox.selectBorder": alpha(p.accentText, 0.5),
        "radio.activeBackground": chosen, "radio.activeForeground": p.text, "radio.activeBorder": alpha(p.accentText, 0.5), "radio.inactiveBackground": none, "radio.inactiveForeground": p.muted, "radio.inactiveBorder": line, "radio.inactiveHoverBackground": row,
        "input.background": field, "input.foreground": p.text, "input.border": none, "input.placeholderForeground": p.faint,
        "inputOption.activeBackground": alpha(p.accentText, 0.18), "inputOption.activeForeground": p.text, "inputOption.activeBorder": none, "inputOption.hoverBackground": alpha(p.text, 0.085),
        "inputValidation.errorBackground": p.raised, "inputValidation.errorBorder": p.error, "inputValidation.errorForeground": p.text, "inputValidation.infoBackground": p.raised, "inputValidation.infoBorder": p.info, "inputValidation.warningBackground": p.raised, "inputValidation.warningBorder": p.warning,
        "dropdown.background": mix(p.surface, p.text, 0.06), "dropdown.listBackground": p.surface, "dropdown.foreground": p.text, "dropdown.border": none,
        "badge.background": alpha(p.accentText, 0.2), "badge.foreground": p.text, "progressBar.background": p.accentText,
        "scrollbar.shadow": none, "scrollbar.background": none, "scrollbarSlider.background": alpha(p.text, 0.12), "scrollbarSlider.hoverBackground": alpha(p.text, 0.28), "scrollbarSlider.activeBackground": alpha(p.text, 0.5),
        "keybindingLabel.background": field, "keybindingLabel.foreground": p.muted, "keybindingLabel.border": none, "keybindingLabel.bottomBorder": none,
        "pickerGroup.foreground": p.faint, "pickerGroup.border": line,
        "quickInput.background": sheet, "quickInput.foreground": p.text, "quickInputTitle.background": none, "quickInputList.focusBackground": chosen, "quickInputList.focusForeground": p.text, "quickInputList.focusIconForeground": p.accentText, "quickInput.list.focusBackground": chosen,
        "menu.background": sheet, "menu.foreground": p.text, "menu.selectionBackground": p.raised, "menu.selectionForeground": p.text, "menu.selectionBorder": none, "menu.separatorBackground": line, "menu.border": line,
        "menubar.selectionBackground": chosen, "menubar.selectionForeground": p.text, "menubar.selectionBorder": none,
        "notifications.background": sheet, "notifications.foreground": p.text, "notifications.border": line, "notificationCenter.border": line, "notificationCenterHeader.background": sheet, "notificationCenterHeader.foreground": p.text, "notificationToast.border": line, "notificationLink.foreground": p.accentText,
        "notificationsErrorIcon.foreground": p.error, "notificationsWarningIcon.foreground": p.warning, "notificationsInfoIcon.foreground": p.second,
        "banner.background": p.raised, "banner.foreground": p.text, "banner.iconForeground": p.accentText,

        "statusBar.background": p.bg, "statusBar.foreground": p.muted, "statusBar.border": none, "statusBar.noFolderBackground": p.bg, "statusBar.noFolderForeground": p.muted, "statusBar.debuggingBackground": p.bg, "statusBar.debuggingForeground": p.accentText, "statusBar.focusBorder": none,
        "statusBarItem.hoverBackground": alpha(p.text, 0.085), "statusBarItem.hoverForeground": p.text, "statusBarItem.activeBackground": alpha(p.text, 0.12), "statusBarItem.focusBorder": p.focus, "statusBarItem.prominentBackground": field, "statusBarItem.prominentForeground": p.text,
        "statusBarItem.remoteBackground": none, "statusBarItem.remoteForeground": p.muted, "statusBarItem.errorBackground": none, "statusBarItem.errorForeground": p.error, "statusBarItem.warningBackground": none, "statusBarItem.warningForeground": p.warning,

        "editorGroup.border": line, "editorGroup.dropBackground": alpha(p.accentText, 0.12), "editorGroup.dropIntoPromptBackground": p.raised, "editorGroup.emptyBackground": none, "editorGroupHeader.tabsBackground": code, "editorGroupHeader.connectedTabsBackground": code, "editorGroupHeader.tabsBorder": none, "editorGroupHeader.noTabsBackground": code, "editorGroupHeader.border": none,
        "tab.activeBackground": chosen, "tab.activeForeground": p.text, "tab.inactiveBackground": none, "tab.inactiveForeground": p.muted, "tab.hoverBackground": row, "tab.hoverForeground": p.text, "tab.border": none, "tab.activeBorder": none, "tab.activeBorderTop": none, "tab.selectedBorderTop": none, "tab.lastPinnedBorder": line, "tab.unfocusedActiveForeground": p.muted, "tab.unfocusedInactiveForeground": p.faint, "tab.activeModifiedBorder": p.accentText, "tab.inactiveModifiedBorder": alpha(p.accentText, 0.5),
        "breadcrumb.background": code, "breadcrumb.foreground": p.faint, "breadcrumb.focusForeground": p.text, "breadcrumb.activeSelectionForeground": p.text, "breadcrumbPicker.background": sheet,

        "editor.background": code, "editor.foreground": p.ink, "editorCursor.foreground": p.cursor, "editorCursor.background": p.onLight,
        "editorLineNumber.foreground": mix(code, p.faint, 0.7), "editorLineNumber.activeForeground": p.accentText, "editorLineNumber.dimmedForeground": mix(code, p.faint, 0.4), "editorGutter.background": none,
        "editor.lineHighlightBackground": alpha(p.text, 0.04), "editor.lineHighlightBorder": none, "editor.selectionBackground": alpha(p.accentText, 0.26), "editor.inactiveSelectionBackground": alpha(p.accentText, 0.14), "editor.selectionHighlightBackground": alpha(p.accentText, 0.14), "editor.selectionHighlightBorder": none,
        "editor.wordHighlightBackground": alpha(p.text, 0.09), "editor.wordHighlightStrongBackground": alpha(p.accentText, 0.18), "editor.wordHighlightTextBackground": alpha(p.text, 0.07), "editor.findMatchBackground": alpha(p.cursor, 0.5), "editor.findMatchHighlightBackground": alpha(p.cursor, 0.2), "editor.findMatchBorder": none, "editor.findMatchHighlightBorder": none, "editor.findRangeHighlightBackground": alpha(p.text, 0.04),
        "editor.hoverHighlightBackground": alpha(p.accentText, 0.14), "editor.rangeHighlightBackground": alpha(p.text, 0.05), "editor.symbolHighlightBackground": alpha(p.accentText, 0.16), "editor.linkedEditingBackground": alpha(p.accentText, 0.16), "editor.foldBackground": alpha(p.text, 0.04), "editor.placeholder.foreground": p.faint, "editorLink.activeForeground": p.accentText,
        "editor.stackFrameHighlightBackground": alpha(p.warning, 0.16), "editor.focusedStackFrameHighlightBackground": alpha(p.success, 0.16),
        "editorWhitespace.foreground": alpha(p.text, 0.14), "editorIndentGuide.background1": alpha(p.text, 0.08), "editorIndentGuide.activeBackground1": alpha(p.text, 0.24), "editorRuler.foreground": alpha(p.text, 0.08), "editorCodeLens.foreground": p.faint, "editorLightBulb.foreground": p.accentText, "editorLightBulbAutoFix.foreground": p.accentText,
        "editorInlayHint.foreground": p.faint, "editorInlayHint.background": alpha(p.text, 0.04), "editorInlayHint.typeForeground": p.faint, "editorInlayHint.parameterForeground": p.faint, "editorGhostText.foreground": p.faint, "git.blame.editorDecorationForeground": alpha(p.muted, 0.55),
        "editorBracketMatch.background": alpha(p.accentText, 0.2), "editorBracketMatch.border": none, "editorUnnecessaryCode.opacity": "#000000a0",
        "editorBracketHighlight.foreground1": read(p.ansi(3)), "editorBracketHighlight.foreground2": read(p.ansi(4)), "editorBracketHighlight.foreground3": read(p.ansi(6)), "editorBracketHighlight.foreground4": read(p.ansi(5)), "editorBracketHighlight.foreground5": read(p.ansi(2)), "editorBracketHighlight.foreground6": read(p.ansi(11)), "editorBracketHighlight.unexpectedBracket.foreground": p.error,
        "editorBracketPairGuide.activeBackground1": alpha(p.ansi(3), 0.5), "editorBracketPairGuide.activeBackground2": alpha(p.ansi(4), 0.5), "editorBracketPairGuide.activeBackground3": alpha(p.ansi(6), 0.5),
        "editorError.foreground": p.error, "editorWarning.foreground": p.warning, "editorInfo.foreground": p.second, "editorHint.foreground": p.muted, "problemsErrorIcon.foreground": p.error, "problemsWarningIcon.foreground": p.warning, "problemsInfoIcon.foreground": p.second,
        "editorOverviewRuler.border": none, "editorOverviewRuler.background": none, "editorOverviewRuler.errorForeground": p.error, "editorOverviewRuler.warningForeground": p.warning, "editorOverviewRuler.infoForeground": p.second, "editorOverviewRuler.findMatchForeground": alpha(p.cursor, 0.7), "editorOverviewRuler.selectionHighlightForeground": alpha(p.text, 0.3), "editorOverviewRuler.wordHighlightForeground": alpha(p.text, 0.25), "editorOverviewRuler.wordHighlightStrongForeground": alpha(p.accentText, 0.4), "editorOverviewRuler.bracketMatchForeground": none, "editorOverviewRuler.rangeHighlightForeground": alpha(p.text, 0.2), "editorOverviewRuler.modifiedForeground": alpha(p.second, 0.7), "editorOverviewRuler.addedForeground": alpha(p.success, 0.7), "editorOverviewRuler.deletedForeground": alpha(p.error, 0.7), "editorOverviewRuler.commonContentForeground": p.faint, "editorOverviewRuler.currentContentForeground": p.accentText, "editorOverviewRuler.incomingContentForeground": p.second,
        "editorGutter.modifiedBackground": p.second, "editorGutter.addedBackground": p.success, "editorGutter.deletedBackground": p.error, "editorGutter.foldingControlForeground": p.faint, "editorGutter.commentRangeForeground": p.strong, "editorGutter.commentGlyphForeground": p.text,
        "editorWidget.background": sheet, "editorWidget.foreground": p.text, "editorWidget.border": line, "editorWidget.resizeBorder": p.accentText,
        "editorSuggestWidget.background": sheet, "editorSuggestWidget.border": line, "editorSuggestWidget.foreground": p.muted, "editorSuggestWidget.selectedBackground": chosen, "editorSuggestWidget.selectedForeground": p.text, "editorSuggestWidget.selectedIconForeground": p.accentText, "editorSuggestWidget.highlightForeground": p.accentText, "editorSuggestWidget.focusHighlightForeground": p.accentText, "editorSuggestWidgetStatus.foreground": p.faint,
        "editorHoverWidget.background": p.raised, "editorHoverWidget.foreground": p.text, "editorHoverWidget.border": p.strong, "editorHoverWidget.statusBarBackground": p.raised, "editorHoverWidget.highlightForeground": p.accentText,
        "editorStickyScroll.background": code, "editorStickyScrollHover.background": card, "editorStickyScroll.border": line, "editorStickyScroll.shadow": alpha("#000000", p.light ? 0.1 : 0.35), "editorStickyScrollGutter.background": code,
        "editorMarkerNavigation.background": sheet, "editorMarkerNavigationError.background": p.error, "editorMarkerNavigationWarning.background": p.warning, "editorMarkerNavigationInfo.background": p.second,
        "peekView.border": alpha(p.accentText, 0.5), "peekViewEditor.background": code, "peekViewEditorGutter.background": code, "peekViewEditorStickyScroll.background": code, "peekViewResult.background": sheet, "peekViewResult.fileForeground": p.text, "peekViewResult.lineForeground": p.muted, "peekViewResult.selectionBackground": chosen, "peekViewResult.selectionForeground": p.text, "peekViewTitle.background": sheet, "peekViewTitleLabel.foreground": p.text, "peekViewTitleDescription.foreground": p.muted, "peekViewEditor.matchHighlightBackground": alpha(p.cursor, 0.24), "peekViewResult.matchHighlightBackground": alpha(p.cursor, 0.24),
        "diffEditor.insertedTextBackground": alpha(p.success, 0.16), "diffEditor.insertedLineBackground": alpha(p.success, 0.1), "diffEditor.removedTextBackground": alpha(p.error, 0.18), "diffEditor.removedLineBackground": alpha(p.error, 0.1), "diffEditor.border": line, "diffEditor.diagonalFill": alpha(p.text, 0.06), "diffEditor.unchangedRegionBackground": card, "diffEditor.unchangedRegionForeground": p.muted, "diffEditor.unchangedCodeBackground": none, "diffEditorGutter.insertedLineBackground": alpha(p.success, 0.16), "diffEditorGutter.removedLineBackground": alpha(p.error, 0.16),
        "multiDiffEditor.headerBackground": sheet, "multiDiffEditor.background": code, "multiDiffEditor.border": line,
        "merge.currentHeaderBackground": alpha(p.accentText, 0.3), "merge.currentContentBackground": alpha(p.accentText, 0.12), "merge.incomingHeaderBackground": alpha(p.second, 0.3), "merge.incomingContentBackground": alpha(p.second, 0.12), "merge.border": none,
        "minimap.background": code, "minimapSlider.background": alpha(p.text, 0.08), "minimapSlider.hoverBackground": alpha(p.text, 0.14), "minimapSlider.activeBackground": alpha(p.text, 0.2),
        "gitDecoration.modifiedResourceForeground": read(p.second, sheet), "gitDecoration.stageModifiedResourceForeground": read(p.second, sheet), "gitDecoration.addedResourceForeground": read(p.success, sheet), "gitDecoration.untrackedResourceForeground": read(p.success, sheet), "gitDecoration.renamedResourceForeground": read(p.success, sheet), "gitDecoration.deletedResourceForeground": p.error, "gitDecoration.stageDeletedResourceForeground": p.error, "gitDecoration.ignoredResourceForeground": p.faint, "gitDecoration.conflictingResourceForeground": p.warning, "gitDecoration.submoduleResourceForeground": p.muted,
        "scmGraph.foreground1": p.accentText, "scmGraph.foreground2": p.second, "scmGraph.foreground3": p.ansi(3), "scmGraph.foreground4": p.ansi(6), "scmGraph.foreground5": p.ansi(9), "scmGraph.historyItemHoverLabelForeground": p.onLight, "scmGraph.historyItemRefColor": p.accentText, "scmGraph.historyItemRemoteRefColor": p.second, "scmGraph.historyItemBaseRefColor": p.ansi(3),

        "panel.background": code, "panel.border": none, "panelTitle.activeForeground": p.text, "panelTitle.inactiveForeground": p.muted, "panelTitle.activeBorder": none, "panelInput.border": none, "panelSection.border": line, "panelSectionHeader.background": none, "panelSectionHeader.foreground": p.text, "panelSectionHeader.border": none, "panelStickyScroll.background": code, "panelTitleBadge.background": alpha(p.accentText, 0.2), "panelTitleBadge.foreground": p.text,
        "terminal.background": p.ground, "terminal.foreground": p.ink, "terminalCursor.foreground": p.cursor, "terminalCursor.background": p.onLight, "terminal.selectionBackground": p.selection, "terminal.inactiveSelectionBackground": alpha(p.selection, 0.6), "terminal.border": line, "terminal.tab.activeBorder": none, "terminal.dropBackground": alpha(p.accentText, 0.12), "terminal.findMatchBackground": alpha(p.cursor, 0.5), "terminal.findMatchHighlightBackground": alpha(p.cursor, 0.2), "terminal.initialHintForeground": p.faint,
        "terminalCommandDecoration.defaultBackground": alpha(p.text, 0.2), "terminalCommandDecoration.successBackground": alpha(p.accentText, 0.7), "terminalCommandDecoration.errorBackground": p.error, "terminalOverviewRuler.cursorForeground": alpha(p.text, 0.3), "terminalOverviewRuler.border": none, "terminalStickyScroll.background": code, "terminalStickyScrollHover.background": card,
        ...Object.fromEntries(["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"].flatMap((n, i) => [["terminal.ansi" + n, p.ansi(i)], ["terminal.ansiBright" + n, p.ansi(i + 8)]])),

        "settings.headerForeground": p.text, "settings.settingsHeaderHoverForeground": p.text, "settings.modifiedItemIndicator": p.accentText, "settings.headerBorder": line, "settings.sashBorder": line, "settings.dropdownBackground": mix(code, p.text, 0.06), "settings.dropdownForeground": p.text, "settings.dropdownBorder": none, "settings.dropdownListBorder": line, "settings.checkboxBackground": field, "settings.checkboxForeground": p.accentText, "settings.checkboxBorder": alpha(p.text, 0.22), "settings.textInputBackground": field, "settings.textInputForeground": p.text, "settings.textInputBorder": none, "settings.numberInputBackground": field, "settings.numberInputForeground": p.text, "settings.numberInputBorder": none, "settings.focusedRowBackground": none, "settings.rowHoverBackground": none, "settings.focusedRowBorder": none,
        "keybindingTable.headerBackground": none, "keybindingTable.rowsBackground": none, "profileBadge.background": p.raised, "profileBadge.foreground": p.text,
        "extensionButton.background": field, "extensionButton.foreground": p.text, "extensionButton.hoverBackground": alpha(p.text, 0.085), "extensionButton.prominentBackground": p.glow, "extensionButton.prominentForeground": p.onLight, "extensionButton.prominentHoverBackground": mix(p.glow, p.text, 0.18), "extensionBadge.remoteBackground": p.accentText, "extensionBadge.remoteForeground": p.onLight, "extensionIcon.starForeground": p.ansi(3), "extensionIcon.verifiedForeground": p.second, "extensionIcon.preReleaseForeground": p.warning, "extensionIcon.sponsorForeground": p.ansi(9), "extensionIcon.privateForeground": p.faint,
        "welcomePage.background": none, "welcomePage.tileBackground": alpha(p.text, 0.04), "welcomePage.tileHoverBackground": alpha(p.text, 0.08), "welcomePage.tileBorder": line, "welcomePage.progress.background": field, "welcomePage.progress.foreground": p.accentText, "walkThrough.embeddedEditorBackground": code, "walkthrough.stepTitle.foreground": p.text,
        "debugIcon.breakpointForeground": p.error, "debugIcon.breakpointDisabledForeground": p.faint, "debugIcon.breakpointUnverifiedForeground": p.faint, "debugIcon.startForeground": p.success, "debugIcon.stopForeground": p.error, "debugIcon.pauseForeground": p.second, "debugIcon.continueForeground": p.second, "debugIcon.stepOverForeground": p.second, "debugIcon.stepIntoForeground": p.second, "debugIcon.stepOutForeground": p.second, "debugIcon.restartForeground": p.success, "debugIcon.disconnectForeground": p.error, "debugToolBar.background": sheet, "debugToolBar.border": line, "debugExceptionWidget.background": sheet, "debugExceptionWidget.border": p.error,
        "debugTokenExpression.name": p.ansi(5), "debugTokenExpression.value": p.text, "debugTokenExpression.string": p.ansi(3), "debugTokenExpression.boolean": p.ansi(6), "debugTokenExpression.number": p.ansi(6), "debugTokenExpression.error": p.error, "debugConsole.infoForeground": p.second, "debugConsole.warningForeground": p.warning, "debugConsole.errorForeground": p.error, "debugConsole.sourceForeground": p.muted, "debugConsoleInputIcon.foreground": p.accentText,
        "testing.iconPassed": p.success, "testing.iconFailed": p.error, "testing.iconErrored": p.error, "testing.iconQueued": p.warning, "testing.iconUnset": p.faint, "testing.iconSkipped": p.faint, "testing.runAction": p.accentText, "testing.peekBorder": p.error, "testing.message.error.lineBackground": alpha(p.error, 0.1),
        "charts.foreground": p.text, "charts.lines": line, "charts.red": p.error, "charts.blue": p.ansi(4), "charts.yellow": p.ansi(3), "charts.orange": p.warning, "charts.green": p.ansi(2), "charts.purple": p.ansi(5),
        "editorCommentsWidget.resolvedBorder": p.strong, "editorCommentsWidget.unresolvedBorder": p.accentText, "commentsView.resolvedIcon": p.faint, "commentsView.unresolvedIcon": p.accentText,
        "notebook.cellBorderColor": line, "notebook.focusedCellBorder": p.accentText, "notebook.cellEditorBackground": alpha(p.text, 0.04), "notebook.selectedCellBackground": chosen, "notebook.editorBackground": code, "notebookStatusSuccessIcon.foreground": p.success, "notebookStatusErrorIcon.foreground": p.error, "notebookStatusRunningIcon.foreground": p.accentText,
        "ports.iconRunningProcessForeground": p.accentText, "remoteHub.decorations.addedForegroundColor": p.success,
        "symbolIcon.functionForeground": p.ansi(4), "symbolIcon.methodForeground": p.ansi(4), "symbolIcon.constructorForeground": p.ansi(4), "symbolIcon.classForeground": p.ansi(6), "symbolIcon.interfaceForeground": p.ansi(6), "symbolIcon.structForeground": p.ansi(6), "symbolIcon.enumeratorForeground": p.ansi(6), "symbolIcon.enumeratorMemberForeground": p.ansi(3), "symbolIcon.variableForeground": p.muted, "symbolIcon.fieldForeground": p.muted, "symbolIcon.propertyForeground": p.muted, "symbolIcon.eventForeground": p.ansi(3), "symbolIcon.keywordForeground": p.ansi(5), "symbolIcon.moduleForeground": p.ansi(5), "symbolIcon.packageForeground": p.ansi(5), "symbolIcon.snippetForeground": p.muted, "symbolIcon.constantForeground": p.ansi(11), "symbolIcon.fileForeground": p.muted, "symbolIcon.folderForeground": p.muted,
        // Error Lens
        "errorLens.errorForeground": alpha(p.error, 0.9), "errorLens.errorBackground": none, "errorLens.errorMessageBackground": none, "errorLens.warningForeground": alpha(p.warning, 0.85), "errorLens.warningBackground": none, "errorLens.warningMessageBackground": none, "errorLens.infoForeground": alpha(p.second, 0.8), "errorLens.infoBackground": none, "errorLens.infoMessageBackground": none, "errorLens.hintForeground": p.faint, "errorLens.hintBackground": none, "errorLens.hintMessageBackground": none,
    };
}

/** What code is made of, in the colours it has in the terminal: many and clear */
function kinds(p) {
    const read = (hex, least) => readable(hex, p.ground, p.text, least);
    return {
        text: p.ink, keyword: read(p.ansi(5)), string: read(p.ansi(3)), escape: read(p.ansi(9)), number: read(p.ansi(9)), constant: read(p.ansi(9)),
        func: read(p.ansi(4)), type: read(p.ansi(6)), macro: read(p.ansi(13)), property: mix(p.ink, p.ansi(12), 0.45), parameter: mix(p.ink, p.ansi(11), 0.45),
        operator: p.muted, comment: readable(mix(p.ansi(8), p.ground, 0.1), p.ground, p.text, 4), tag: read(p.ansi(5)), attribute: read(p.ansi(6)),
        link: p.accentText, error: p.error, added: p.success, removed: p.error, changed: p.second,
    };
}

function tokenColors(k) {
    const rule = (color, scopes, fontStyle) => ({ scope: scopes, settings: { ...(color ? { foreground: color } : {}), ...(fontStyle !== undefined ? { fontStyle } : {}) } });
    return [
        { settings: { foreground: k.text } },
        rule(k.comment, ["comment", "punctuation.definition.comment", "string.quoted.docstring"], ""),
        rule(k.string, ["string", "markup.inline.raw", "markup.fenced_code.block", "markup.raw", "string.unquoted.uri", "string.unquoted.path", "string.unquoted.spath"]),
        rule(k.escape, ["constant.character.escape", "constant.other.placeholder", "string.regexp", "punctuation.definition.template-expression", "punctuation.section.embedded", "markup.punctuation.list", "punctuation.definition.interpolation"]),
        rule(k.number, ["constant.numeric", "keyword.other.unit", "constant.other.color"]),
        rule(k.constant, ["constant.language", "constant.other", "support.constant", "variable.other.enummember", "variable.other.constant", "entity.name.constant"]),
        rule(k.keyword, ["keyword", "storage", "storage.type", "storage.modifier", "keyword.other", "variable.language", "keyword.control", "punctuation.definition.keyword", "entity.name.tag.yaml.key"]),
        rule(k.operator, ["keyword.operator", "punctuation", "meta.brace", "meta.delimiter", "keyword.operator.assignment", "storage.type.function.arrow"]),
        rule(k.keyword, ["keyword.operator.new", "keyword.operator.expression", "keyword.operator.logical.python", "keyword.operator.word"]),
        rule(k.func, ["entity.name.function", "support.function", "variable.function", "meta.function-call.generic", "entity.other.attribute-name.id"]),
        rule(k.macro, ["entity.name.function.macro", "entity.name.function.decorator", "meta.attribute", "entity.name.label", "storage.type.annotation", "punctuation.definition.annotation"]),
        rule(k.type, ["entity.name.type", "entity.name.class", "entity.name.namespace", "entity.name.module", "entity.name.struct", "entity.name.enum", "entity.name.trait", "entity.name.interface", "entity.other.inherited-class", "support.class", "support.type", "storage.type.java", "storage.type.kotlin"]),
        rule(k.text, ["variable", "variable.other", "variable.other.readwrite", "meta.embedded", "source.groovy.embedded"]),
        rule(k.parameter, ["variable.parameter", "variable.parameter.function"]),
        rule(k.property, ["variable.other.property", "variable.other.member", "meta.object-literal.key", "support.type.property-name", "support.variable.property", "variable.object.property", "entity.name.variable.field"]),
        rule(k.func, ["support.type.property-name.toml", "entity.other.attribute-name.multipart.nix", "entity.other.attribute-name.single.nix", "support.type.property-name.json", "entity.name.tag.yaml", "entity.name.section.group-title.ini", "support.type.property-name.table"]),
        rule(k.tag, ["entity.name.tag", "support.class.component"]),
        rule(k.attribute, ["entity.other.attribute-name"]),
        rule(k.keyword, ["markup.heading", "entity.name.section", "punctuation.definition.heading"], "bold"),
        rule(undefined, ["markup.bold"], "bold"), rule(k.parameter, ["markup.italic"], "italic"), rule(undefined, ["markup.strikethrough"], "strikethrough"),
        rule(k.link, ["markup.underline.link", "string.other.link", "constant.other.reference.link"]), rule(k.comment, ["markup.quote"]),
        rule(k.added, ["markup.inserted", "punctuation.definition.inserted"]), rule(k.removed, ["markup.deleted", "punctuation.definition.deleted"]), rule(k.changed, ["markup.changed", "meta.diff.header", "meta.diff.range"]),
        rule(k.error, ["invalid", "invalid.illegal"]), rule(k.comment, ["invalid.deprecated"], "strikethrough"),
        rule(k.keyword, ["source.qml keyword", "support.class.import.qml"]), rule(k.type, ["support.class.component.qml", "entity.name.class.qml", "entity.other.inherited-class.qml"]), rule(k.property, ["entity.other.attribute-name.qml", "support.type.property-name.qml"]),
    ];
}

function semanticColors(k) {
    return {
        "namespace": k.type, "type": k.type, "typeAlias": k.type, "class": k.type, "struct": k.type, "enum": k.type, "interface": k.type, "typeParameter": k.type, "builtinType": k.type, "union": k.type, "selfTypeKeyword": k.type, "deriveHelper": k.macro, "derive": k.type,
        "enumMember": k.constant, "constParameter": k.constant, "static": k.constant, "variable.constant": k.constant, "boolean": k.constant, "number": k.number, "character": k.string, "string": k.string, "escapeSequence": k.escape, "formatSpecifier": k.escape,
        "function": k.func, "method": k.func, "macro": k.macro, "macroBang": k.macro, "attribute": k.macro, "attributeBracket": k.operator, "decorator": k.macro, "lifetime": k.escape, "label": k.macro,
        "variable": k.text, "parameter": k.parameter, "property": k.property, "selfKeyword": k.keyword, "keyword": k.keyword, "operator": k.operator, "punctuation": k.operator, "comment": k.comment, "unresolvedReference": k.error,
        "*.unsafe": { "foreground": k.error },
    };
}

/** Writes everything the editor reads. The picture first: a new colour theme is the sign to look for it. */
function write(tokensFile, out, options = {}) {
    const tokens = JSON.parse(fs.readFileSync(tokensFile, "utf8"));
    if (!tokens.colors) throw new Error("no colours in " + tokensFile);
    const p = palette(tokens), k = kinds(p);
    fs.mkdirSync(out, { recursive: true });
    // In one go and in place: the editor watches the file itself, and a new file under the old name is another one
    const put = (name, value) => {
        const file = path.join(out, name), text = typeof value === "string" ? value : JSON.stringify(value);
        let old; try { old = fs.readFileSync(file, "utf8"); } catch { /* the first time */ }
        if (old !== text) fs.writeFileSync(file, text);
    };
    put("plate.json", { ...picture(tokens, options), album: tokens.album, plate: tokens.plate, light: p.light, accentText: p.accentText, hours: p.hours });
    const theme = { name: "Strix", type: p.light ? "light" : "dark", semanticHighlighting: true, colors: { ...workbench(p), ...aboveSixteen(tokensFile) }, tokenColors: tokenColors(k), semanticTokenColors: semanticColors(k) };
    // One file for each side: which one is shown is a setting of the editor, and only the shown one is read
    put(p.light ? "light.json" : "dark.json", theme);
    if (!fs.existsSync(path.join(out, p.light ? "dark.json" : "light.json"))) put(p.light ? "dark.json" : "light.json", { ...theme, type: p.light ? "dark" : "light" });
    put("signs.json", fileSigns(p, options.signFont));
    return p.light;
}

/** The picture of the plate and the place of its own light, from the list of the albums */
function picture(tokens, { albums, pictures }) {
    if (!albums || !pictures) return {};
    try {
        const own = path.join(tokens.dir || "", "wallpaper.jpg");
        const plate = JSON.parse(fs.readFileSync(albums, "utf8")).find(a => a.id === tokens.album)?.plates.find(x => x.id === tokens.plate);
        if (!plate) return fs.existsSync(own) ? { picture: own } : {};
        const file = tokens.appearance === "light" && plate.light ? plate.file.replace(".jpg", "-light.jpg") : plate.file;
        return { picture: path.join(pictures, file), glow: plate.glow || undefined };
    } catch { return {}; }
}

/** The tokens of the session, else those of the machine */
function tokensFile() {
    const session = process.env.STRIX_CODE_SESSION || "strix/theme";
    return [process.env.XDG_RUNTIME_DIR, "/run"].filter(Boolean).map(run => path.join(run, session, "tokens.json")).find(f => fs.existsSync(f));
}
const options = () => ({ albums: process.env.STRIX_CODE_ALBUMS, pictures: process.env.STRIX_CODE_PICTURES, signFont: process.env.STRIX_CODE_SIGNS });

/** The colours of the terminal above the sixteen which a theme of the desktop sets: some of the cube, all the greys */
const above = [16, 17, 22, 28, 52, 124, 160, ...Array.from({ length: 24 }, (_, i) => 232 + i)];
/** What such a colour is in every terminal, for a theme that does not set it */
const usual = n => {
    if (n >= 232) return "#" + two(8 + 10 * (n - 232)).repeat(3);
    const step = v => v ? 55 + 40 * v : 0, i = n - 16;
    return "#" + [Math.floor(i / 36), Math.floor(i / 6) % 6, i % 6].map(v => two(step(v))).join("");
};
/** They stand in the theme of Ghostty, beside the tokens */
function aboveSixteen(tokensFile) {
    let text = ""; try { text = fs.readFileSync(path.join(path.dirname(tokensFile), "ghostty"), "utf8"); } catch { /* a folder with the tokens alone */ }
    const set = Object.fromEntries([...text.matchAll(/^palette\s*=\s*(\d+)=(#[0-9a-fA-F]{6})/gm)].map(m => [m[1], m[2]]));
    return Object.fromEntries(above.map(n => ["strix.terminal" + n, set[n] || usual(n)]));
}

/** The names of the tokens the style sheet reads as --vscode-strix-* */
const colours = () => [...fs.readFileSync(__filename, "utf8").matchAll(/"(strix\.\w+)":/g)].map(m => m[1]);

module.exports = { write, tokensFile, options, palette, colours, above, usual };

if (require.main === module) {
    const [tokens = tokensFile(), out = process.env.STRIX_CODE_THEME] = process.argv.slice(2);
    if (!tokens || !out) { console.error("theme.js: no tokens.json or no folder to write to"); process.exit(1); }
    console.log(write(tokens, out, options()) ? "light" : "dark");
}
