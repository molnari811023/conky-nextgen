#{{{
#  Conky NextGen Framework
#  Author: István Molnár
#  GitHub: https://github.com/molnari811023/conky-nextgen
#  Description: Modular Conky UI framework (Lua engine + Bash backend)
#}}}
#{{{
# ## widget_schema.py
#
# Headless widget/schema metadata (no GTK/Qt): the single source of truth
# for the designer widget property panel and Lua generation. Defines a
# `Kind` enum of editor kinds, shared `PropertySpec` field templates
# (grouped by section), per-type property lists with defaults and label
# overrides, and a small public API to query them. Modeled on Conky-Studio's
# registry.py, replacing the legacy WIDGET_TYPE_FIELDS / WIDGET_DEFAULTS.
#
# **Exposed/global:**
# - `Kind` — editor kind constants (int, enum, string, color, stops, ...)
# - `PropertySpec` — frozen dataclass describing one widget property
# - `WidgetSpec` — frozen dataclass describing one widget type
# - `widgets()` — ordered list of WidgetSpec
# - `widget_types()` — ordered list of widget type names
# - `props_for(wtype)` — ordered PropertySpec list for one widget type
# - `spec_for(key)` — shared PropertySpec template for a key (or None)
# - `defaults_for(wtype)` — {key: default} dict (legacy WIDGET_DEFAULTS)
# - `field_order()` — canonical leftover ordering (legacy FIELD_ORDER)
# - `string_fields()` — keys always coerced to strings
#
# **Used by / input data:** consumes no files; supplies the designer
# property panel and Lua generation with field kinds, defaults and order.
#}}}
"""PropertySpec metadata for designer widgets.

Headless (no GTK/Qt) — single source of truth for the widget property panel
and Lua generation. Modeled on Conky-Studio's registry.py.

API:
    widgets()          -> ordered list[WidgetSpec]
    widget_types()     -> ordered list[str]
    props_for(wtype)   -> ordered list[PropertySpec] for one widget type
    spec_for(key)      -> shared PropertySpec template for a key (or None)
    defaults_for(wtype)-> {key: default} dict (legacy WIDGET_DEFAULTS)
    field_order()      -> canonical leftover ordering (legacy FIELD_ORDER)
    string_fields()    -> set of keys always coerced to strings
"""

from dataclasses import dataclass


# ── editor kinds ──

class Kind:
    INT = "int"
    FLOAT = "float"
    BOOL = "bool"
    ENUM = "enum"
    STRING = "string"
    TEMPLATE = "template"   # conky template text, e.g. ${cpu}
    FONT = "font"
    PATH = "path"
    COLOR = "color"         # single "#RRGGBB"
    STOPS = "stops"         # gradient stop list [[pos, "#RRGGBB", alpha], ...]
    CODE = "code"
    DRAW_ME = "draw_me"     # conditional draw: true/false / conky template / lua fn


# Kinds whose stored value is always a string (unless string=False).
STRING_KINDS = {Kind.STRING, Kind.TEMPLATE, Kind.FONT, Kind.PATH,
                Kind.COLOR, Kind.ENUM, Kind.CODE}


@dataclass(frozen=True)
class PropertySpec:
    key: str
    label: str
    kind: str
    group: str = ""
    help: str = ""
    default: object = None
    min: float = None
    max: float = None
    step: float = None
    choices: tuple = ()
    choice_labels: tuple = ()
    string: bool = False   # force string coercion (like legacy STRING_FIELDS)


@dataclass(frozen=True)
class WidgetSpec:
    type: str
    label: str
    props: tuple

    def defaults(self):
        return {p.key: p.default for p in self.props if p.default is not None}


# ── section headings ──

G_POSITION = "Position"
G_SIZE = "Size"
G_VALUE = "Value"
G_TEXT = "Text"
G_CONTENT = "Content"
G_APPEARANCE = "Appearance"
G_COLORS = "Colors"
G_BEHAVIOR = "Behavior"


def _f(key, label, kind, group="", help="", **kw):
    return PropertySpec(key=key, label=label, kind=kind, group=group,
                        help=help, **kw)


# ── shared field templates (kind/label/group/help; default set per type) ──

FIELD_TEMPLATES = {
    "view": _f("view", "View(s)", Kind.STRING, G_BEHAVIOR,
               "Comma-separated view names this widget belongs to.",
               string=True),
    "group": _f("group", "Group", Kind.STRING, G_BEHAVIOR,
                "Item group name (view switching).", string=True),
    "click": _f("click", "Click action", Kind.STRING, G_BEHAVIOR,
                "Mouse action on click, e.g. MOUSE_CLICK_LEFT.",
                string=True),
    "click_view": _f("click_view", "Click view", Kind.STRING, G_BEHAVIOR,
                     "View to switch to on click.", string=True),
    "header": _f("header", "Group header", Kind.BOOL, G_BEHAVIOR,
                 "Keep item visible when its group is collapsed."),
    "expand": _f("expand", "Expand / collapse", Kind.STRING, G_BEHAVIOR,
                 "Toggle group collapse on click (true or group name).",
                 string=True),
    "drag": _f("drag", "Drag action", Kind.STRING, G_BEHAVIOR,
               "Drag mode: 'group' (reorder), 'group_free' (offset), or Lua function.",
               string=True),
    "draw_me": _f("draw_me", "Draw if", Kind.DRAW_ME, G_BEHAVIOR,
                  "Conditional drawing: true/false, Conky template (${...}), "
                  "or a Lua function/expression ending in () — draws only "
                  "when it evaluates to 1/true.", string=True),

    "x": _f("x", "X", Kind.INT, G_POSITION, "Horizontal position (px).", min=0),
    "y": _f("y", "Y", Kind.INT, G_POSITION, "Vertical position (px).", min=0),
    "x1": _f("x1", "X1", Kind.INT, G_POSITION, "Start point X (px)."),
    "y1": _f("y1", "Y1", Kind.INT, G_POSITION, "Start point Y (px)."),
    "x2": _f("x2", "X2", Kind.INT, G_POSITION, "End point X (px)."),
    "y2": _f("y2", "Y2", Kind.INT, G_POSITION, "End point Y (px)."),

    "w": _f("w", "Width", Kind.INT, G_SIZE, "Width (px).", min=0),
    "h": _f("h", "Height", Kind.INT, G_SIZE, "Height (px).", min=0),
    "width": _f("width", "Width", Kind.INT, G_SIZE, "Width (px).", min=0),
    "height": _f("height", "Height", Kind.INT, G_SIZE, "Height (px).", min=0),
    "radius": _f("radius", "Radius", Kind.INT, G_SIZE, "Corner / ring radius (px).", min=0),
    "thickness": _f("thickness", "Thickness", Kind.INT, G_SIZE, "Line / ring thickness (px).", min=0),
    "border_width": _f("border_width", "Border width", Kind.INT, G_SIZE, "Border width (px).", min=0),
    "line_width": _f("line_width", "Line width", Kind.INT, G_SIZE, "Graph line width (px).", min=0),
    "wrap_width": _f("wrap_width", "Wrap width", Kind.INT, G_SIZE,
                     "Text wrap width in px (nil = no wrap).", min=0),
    "wrap_dic": _f("wrap_dic", "Hyphenation dict", Kind.PATH, G_TEXT,
                   "Hyphenation dictionary (.dic path) for word wrapping.",
                   string=True),
    "cell_w": _f("cell_w", "Cell width", Kind.INT, G_SIZE, "Calendar cell width (px).", min=0),
    "row_h": _f("row_h", "Row height", Kind.INT, G_SIZE, "Calendar row height (px).", min=0),
    "weeknum_size": _f("weeknum_size", "Week number size", Kind.INT, G_TEXT,
                       "Calendar week-number font size (px).", min=0),
    "popup_size": _f("popup_size", "Popup size", Kind.INT, G_TEXT,
                     "Calendar month/year popup font size (px).", min=0),
    "tick_width_hour": _f("tick_width_hour", "Tick width (hour)", Kind.INT, G_APPEARANCE, "Hour tick width (px).", min=0),
    "tick_width_minute": _f("tick_width_minute", "Tick width (min)", Kind.INT, G_APPEARANCE, "Minute tick width (px).", min=0),
    "number_size": _f("number_size", "Number size", Kind.INT, G_TEXT, "Clock number size (px).", min=0),
    "number_radius": _f("number_radius", "Number radius", Kind.FLOAT, G_TEXT,
                        "Clock number ring radius (fraction of clock radius).", min=0, max=1, step=0.05),
    "hour_hand_width": _f("hour_hand_width", "Hour hand width", Kind.INT, G_APPEARANCE, "Hour hand width (px).", min=0),
    "minute_hand_width": _f("minute_hand_width", "Minute hand width", Kind.INT, G_APPEARANCE, "Minute hand width (px).", min=0),
    "second_hand_width": _f("second_hand_width", "Second hand width", Kind.INT, G_APPEARANCE, "Second hand width (px).", min=0),
    "center_radius": _f("center_radius", "Center radius", Kind.INT, G_APPEARANCE, "Clock center dot radius (px).", min=0),

    "font": _f("font", "Font", Kind.FONT, G_TEXT, "Font family name.", string=True),
    "path": _f("path", "Path", Kind.PATH, G_CONTENT,
               "File path to the image / SVG.", string=True),
    "size": _f("size", "Size", Kind.INT, G_TEXT, "Font size (px).", min=0),
    "weight": _f("weight", "Weight", Kind.ENUM, G_TEXT, "Font weight.",
                 choices=("normal", "bold"), choice_labels=("Normal", "Bold"),
                 string=True),
    "slant": _f("slant", "Slant", Kind.ENUM, G_TEXT, "Font slant.",
                choices=("normal", "italic"), choice_labels=("Normal", "Italic"),
                string=True),
    "align": _f("align", "Align", Kind.ENUM, G_TEXT, "Text alignment.",
                choices=("left", "center", "right"),
                choice_labels=("Left", "Center", "Right"), string=True),

    "text": _f("text", "Text", Kind.TEMPLATE, G_CONTENT,
               "Text / conky template, e.g. ${cpu}.", string=True),
    "value": _f("value", "Value", Kind.TEMPLATE, G_VALUE,
                "Conky template, e.g. ${cpu} ${mem}.", string=True),
    "min": _f("min", "Min", Kind.INT, G_VALUE, "Scale minimum (default 0)."),
    "max": _f("max", "Max", Kind.INT, G_VALUE, "Scale maximum."),
    "autoscale": _f("autoscale", "Autoscale", Kind.BOOL, G_VALUE,
                    "Scale to data max instead of fixed max."),
    "angle": _f("angle", "Angle", Kind.FLOAT, G_VALUE, "Rotation angle (degrees).", step=1),
    "key": _f("key", "Key", Kind.STRING, G_VALUE,
              "Graph data key (stacked graphs).", string=True),

    "mode": _f("mode", "Mode", Kind.ENUM, G_APPEARANCE,
               "Rendering mode.",
               choices=("ring", "smooth", "dot", "polygon"),
               choice_labels=("Ring", "Smooth", "Dot", "Polygon"),
               string=True),
    "blocks": _f("blocks", "Blocks", Kind.INT, G_APPEARANCE,
                 "Number of blocks (block/dot/polygon modes).", min=2),
    "blocks_width": _f("blocks_width", "Block width", Kind.INT, G_APPEARANCE,
                       "Block width in px (default = bar height).", min=1),
    "sides": _f("sides", "Sides", Kind.INT, G_APPEARANCE,
                "Polygon side count (>= 3).", min=3),
    "graph_type": _f("graph_type", "Graph type", Kind.ENUM, G_APPEARANCE,
                     "Graph rendering style.",
                     choices=("line", "fill"), choice_labels=("Line", "Fill"),
                     string=True),
    "grid": _f("grid", "Grid", Kind.BOOL, G_APPEARANCE, "Show graph grid."),
    "grid_steps": _f("grid_steps", "Grid steps", Kind.INT, G_APPEARANCE,
                     "Number of grid divisions.", min=1),
    "sectors": _f("sectors", "Sectors", Kind.INT, G_APPEARANCE,
                  "Number of ring segments.", min=1),
    "start_angle": _f("start_angle", "Start angle", Kind.FLOAT, G_APPEARANCE,
                      "Ring start angle (degrees).", step=1),
    "end_angle": _f("end_angle", "End angle", Kind.FLOAT, G_APPEARANCE,
                    "Ring end angle (degrees).", step=1),
    "sector_size": _f("sector_size", "Sector size", Kind.FLOAT, G_APPEARANCE,
                      "Sector size in degrees (auto when unset).", min=0, step=1),
    "style_type": _f("style_type", "Style", Kind.ENUM, G_APPEARANCE,
                     "Line style.",
                     choices=("solid", "dashed", "dotted"),
                     choice_labels=("Solid", "Dashed", "Dotted"), string=True),
    "dash": _f("dash", "Dash", Kind.FLOAT, G_APPEARANCE, "Dash length (px).", min=0, step=1),
    "dash_on": _f("dash_on", "Dash on", Kind.INT, G_APPEARANCE, "Dash on length (px).", min=0),
    "dash_off": _f("dash_off", "Dash off", Kind.INT, G_APPEARANCE, "Dash off length (px).", min=0),
    "dot_on": _f("dot_on", "Dot on", Kind.INT, G_APPEARANCE, "Dot on length (px).", min=0),
    "dot_off": _f("dot_off", "Dot off", Kind.INT, G_APPEARANCE, "Dot off length (px).", min=0),

    "scale_mode": _f("scale_mode", "Scale mode", Kind.ENUM, G_APPEARANCE,
                     "Image scaling filter.",
                     choices=("bilinear", "nearest", "good"),
                     choice_labels=("Bilinear", "Nearest", "Good"), string=True),
    "shape": _f("shape", "Shape", Kind.STRING, G_APPEARANCE,
                "Clip shape, e.g. \"circle\".", string=True),
    "rotate": _f("rotate", "Rotate", Kind.FLOAT, G_APPEARANCE,
                 "Rotation angle (degrees).", step=1),
    "crop": _f("crop", "Crop", Kind.STRING, G_APPEARANCE,
               "Crop rect as { x, y, w, h }."),
    "alpha": _f("alpha", "Alpha", Kind.FLOAT, G_APPEARANCE,
                "Opacity 0..1.", min=0, max=1, step=0.05),
    "tint": _f("tint", "Tint", Kind.COLOR, G_APPEARANCE, "Tint color #RRGGBB."),
    "tint_alpha": _f("tint_alpha", "Tint alpha", Kind.FLOAT, G_APPEARANCE,
                     "Tint opacity 0..1.", min=0, max=1, step=0.05),

    "segments": _f("segments", "Segments", Kind.INT, G_APPEARANCE,
                   "Arc line segments.", min=3, max=100),
    "arc_color": _f("arc_color", "Arc color", Kind.COLOR, G_COLORS, "Arc line color #RRGGBB."),
    "arc_alpha": _f("arc_alpha", "Arc alpha", Kind.FLOAT, G_COLORS,
                    "Arc opacity 0..1.", min=0, max=1, step=0.05),
    "arc_width": _f("arc_width", "Arc width", Kind.INT, G_SIZE, "Arc line width (px).", min=1),
    "horizon": _f("horizon", "Horizon line", Kind.BOOL, G_APPEARANCE, "Draw horizon line."),
    "horizon_color": _f("horizon_color", "Horizon color", Kind.COLOR, G_COLORS,
                        "Horizon line color #RRGGBB."),

    "show_ticks": _f("show_ticks", "Show ticks", Kind.BOOL, G_APPEARANCE, "Draw clock ticks."),
    "show_numbers": _f("show_numbers", "Show numbers", Kind.BOOL, G_APPEARANCE, "Draw clock numbers."),
    "show_seconds": _f("show_seconds", "Show seconds", Kind.BOOL, G_APPEARANCE, "Draw second hand."),
    "show_weeknums": _f("show_weeknums", "Show week numbers", Kind.BOOL, G_APPEARANCE,
                        "Show calendar week number column."),

    "fg": _f("fg", "Foreground", Kind.STOPS, G_COLORS, "Gradient stops."),
    "bg": _f("bg", "Background", Kind.STOPS, G_COLORS, "Gradient stops."),
    "border": _f("border", "Border", Kind.STOPS, G_COLORS, "Gradient stops."),
    "color": _f("color", "Color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "grid_color": _f("grid_color", "Grid color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "alarm_color": _f("alarm_color", "Alarm color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "alarm_alpha": _f("alarm_alpha", "Alarm alpha", Kind.FLOAT, G_COLORS,
                      "Alarm color opacity 0..1.", min=0, max=1, step=0.05),
    "tick_color": _f("tick_color", "Tick color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "number_color": _f("number_color", "Number color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "hour_color": _f("hour_color", "Hour color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "minute_color": _f("minute_color", "Minute color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "second_color": _f("second_color", "Second color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "center_color": _f("center_color", "Center color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "color_month": _f("color_month", "Month color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "color_weekdays": _f("color_weekdays", "Weekday color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "color_days": _f("color_days", "Day color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "color_today": _f("color_today", "Today color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "color_outside": _f("color_outside", "Outside color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "color_weeknums": _f("color_weeknums", "Week number color", Kind.STOPS, G_COLORS, "Gradient stops."),
    "color_popup": _f("color_popup", "Popup color", Kind.STOPS, G_COLORS,
                      "Month/year popup gradient stops."),

    # ── Sunburst / Treemap hierarchical charts ──
    "inner_radius": _f("inner_radius", "Inner radius", Kind.INT, G_SIZE,
                       "Center circle radius (px).", min=8, max=300),
    "ring_width": _f("ring_width", "Ring width", Kind.INT, G_SIZE,
                     "Width of each concentric ring (px).", min=4, max=150),
    "ring_gap": _f("ring_gap", "Ring gap", Kind.INT, G_SIZE,
                   "Gap between concentric rings (px).", min=0, max=20),
    "slice_gap": _f("slice_gap", "Slice gap", Kind.FLOAT, G_SIZE,
                    "Gap between adjacent wedges (px).", min=0, max=20, step=0.5),
    "max_depth": _f("max_depth", "Max depth", Kind.INT, G_APPEARANCE,
                    "Maximum visible hierarchy levels.", min=1, max=8),
    "min_depth_limit": _f("min_depth_limit", "Min zoom depth", Kind.INT, G_BEHAVIOR,
                          "Minimum depth when zooming with scroll wheel.", min=1, max=6),
    "max_depth_limit": _f("max_depth_limit", "Max zoom depth", Kind.INT, G_BEHAVIOR,
                          "Maximum depth when zooming with scroll wheel.", min=1, max=8),
    "sweep_angle": _f("sweep_angle", "Sweep angle", Kind.FLOAT, G_APPEARANCE,
                      "Total angular span in degrees (360 = full circle).", min=30, max=360, step=15),
    "min_angle": _f("min_angle", "Min wedge angle", Kind.FLOAT, G_APPEARANCE,
                    "Minimum wedge angle in radians.", min=0.001, max=0.5, step=0.005),
    "depth_fade": _f("depth_fade", "Depth darken", Kind.FLOAT, G_COLORS,
                     "Color darkening factor per depth level (0..0.8).", min=0, max=0.8, step=0.05),
    "color_mode": _f("color_mode", "Color mode", Kind.ENUM, G_COLORS,
                     "Coloring strategy: Baobab gradient wheel or discrete palette.",
                     choices=("baobab", "palette"),
                     choice_labels=("Baobab wheel", "Discrete palette"), string=True),
    "palette": _f("palette", "Color palette", Kind.CODE, G_COLORS,
                  "Lua array of hex colors, e.g. {\"#ef2929\", \"#f57900\", ...}."),
    "border_color": _f("border_color", "Border color", Kind.COLOR, G_COLORS,
                       "Wedge/cell border color #RRGGBB."),
    "border_alpha": _f("border_alpha", "Border alpha", Kind.FLOAT, G_COLORS,
                       "Border opacity 0..1.", min=0, max=1, step=0.05),
    "continued_color": _f("continued_color", "Continued color", Kind.COLOR, G_COLORS,
                          "Outer continued arc color #RRGGBB."),
    "continued_alpha": _f("continued_alpha", "Continued alpha", Kind.FLOAT, G_COLORS,
                          "Continued arc opacity 0..1.", min=0, max=1, step=0.05),
    "show_continued": _f("show_continued", "Show continued arc", Kind.BOOL, G_APPEARANCE,
                         "Draw outer indicator arc when subtree continues."),
    "show_subtips": _f("show_subtips", "Show subtips", Kind.BOOL, G_APPEARANCE,
                       "Draw radial child labels on hover."),
    "center_bg": _f("center_bg", "Center bg", Kind.COLOR, G_COLORS,
                    "Center disk fill color #RRGGBB."),
    "center_bg_alpha": _f("center_bg_alpha", "Center bg alpha", Kind.FLOAT, G_COLORS,
                          "Center disk opacity 0..1.", min=0, max=1, step=0.05),
    "center_border": _f("center_border", "Center border", Kind.COLOR, G_COLORS,
                        "Center disk border color #RRGGBB."),
    "center_font": _f("center_font", "Center font", Kind.FONT, G_TEXT,
                      "Font family for center labels.", string=True),
    "center_size": _f("center_size", "Center size", Kind.INT, G_TEXT,
                      "Center main label font size.", min=6, max=48),
    "sublabel_size": _f("sublabel_size", "Sublabel size", Kind.INT, G_TEXT,
                        "Sublabel font size.", min=6, max=36),
    "sublabel_color": _f("sublabel_color", "Sublabel color", Kind.COLOR, G_COLORS,
                         "Sublabel text color #RRGGBB."),
    "center_label": _f("center_label", "Center label", Kind.STRING, G_CONTENT,
                       "Fallback center label text or Lua function.", string=True),
    "center_sublabel": _f("center_sublabel", "Center sublabel", Kind.STRING, G_CONTENT,
                          "Fallback center sublabel text or Lua function.", string=True),
    "padding": _f("padding", "Padding", Kind.INT, G_SIZE,
                  "Nested cell padding (px).", min=0, max=20),
    "min_width": _f("min_width", "Min cell width", Kind.INT, G_APPEARANCE,
                    "Minimum cell width to draw (px).", min=1, max=50),
    "min_height": _f("min_height", "Min cell height", Kind.INT, G_APPEARANCE,
                     "Minimum cell height to draw (px).", min=1, max=50),
    "layout": _f("layout", "Layout", Kind.ENUM, G_APPEARANCE,
                 "Treemap layout algorithm.",
                 choices=("slice", "squarified"),
                 choice_labels=("Baobab slice", "Squarified"), string=True),
    "label_size": _f("label_size", "Label size", Kind.INT, G_TEXT,
                     "Cell label font size.", min=6, max=36),
    "label_color": _f("label_color", "Label color", Kind.COLOR, G_COLORS,
                      "Cell label color #RRGGBB."),
    "text_padding": _f("text_padding", "Text padding", Kind.INT, G_TEXT,
                       "Inner text margin inside cells (px).", min=0, max=20),
    "header_height": _f("header_height", "Header height", Kind.INT, G_APPEARANCE,
                        "Optional container header bar height (0 = Baobab style).", min=0, max=32),
    "show_tooltip": _f("show_tooltip", "Show tooltip", Kind.BOOL, G_APPEARANCE,
                       "Show floating hover tooltip."),
    "hover_highlight": _f("hover_highlight", "Hover highlight", Kind.BOOL, G_BEHAVIOR,
                          "Highlight hovered wedge/cell."),
    "scroll_zoom": _f("scroll_zoom", "Scroll depth zoom", Kind.BOOL, G_BEHAVIOR,
                      "Adjust visible depth with mouse wheel."),
    "reset_on_window_leave": _f("reset_on_window_leave", "Reset on leave", Kind.BOOL, G_BEHAVIOR,
                                "Reset drill stack when cursor leaves window."),
    "interactive": _f("interactive", "Interactive", Kind.BOOL, G_BEHAVIOR,
                      "Attach mouse hover/click/scroll handlers."),
    "data": _f("data", "Data tree (Lua)", Kind.CODE, G_CONTENT,
               "Lua table or function() returning { center_label=..., children={...} }."),
    "on_drill": _f("on_drill", "On drill (Lua)", Kind.CODE, G_BEHAVIOR,
                   "Optional Lua function(node, stack, item) called on drill-down."),
    "on_click": _f("on_click", "On click (Lua)", Kind.CODE, G_BEHAVIOR,
                   "Optional Lua function(node, item) overriding default click."),
    "on_hover": _f("on_hover", "On hover (Lua)", Kind.CODE, G_BEHAVIOR,
                   "Optional Lua function(node, ...) called on hover."),

    # ── BarChart (vertical / clustered bars) ──
    "cluster_gap": _f("cluster_gap", "Cluster gap", Kind.INT, G_SIZE,
                      "Horizontal gap between bar clusters (px).", min=0, max=40),
    "bar_gap": _f("bar_gap", "Bar gap", Kind.INT, G_SIZE,
                  "Gap between bars inside a cluster (px).", min=0, max=20),
    "bar_radius": _f("bar_radius", "Bar top radius", Kind.INT, G_APPEARANCE,
                     "Rounded top corner radius (px).", min=0, max=16),
    "bar_color": _f("bar_color", "Single bar color", Kind.COLOR, G_COLORS,
                    "Optional single override color #RRGGBB (blank uses palette)."),
    "bar_alpha": _f("bar_alpha", "Bar alpha", Kind.FLOAT, G_COLORS,
                    "Bar fill opacity 0..1.", min=0, max=1, step=0.05),
    "min_value": _f("min_value", "Min scale", Kind.FLOAT, G_VALUE,
                    "Minimum baseline value.", step=1),
    "max_value": _f("max_value", "Max scale", Kind.FLOAT, G_VALUE,
                    "Fixed max value when autoscale is off.", min=1, step=10),
    "zero_height": _f("zero_height", "Zero bar height", Kind.INT, G_APPEARANCE,
                      "Minimum height (px) for 0-value bars.", min=0, max=10),
    "show_grid": _f("show_grid", "Show grid", Kind.BOOL, G_APPEARANCE,
                    "Draw horizontal background grid lines."),
    "grid_alpha": _f("grid_alpha", "Grid alpha", Kind.FLOAT, G_COLORS,
                     "Grid line opacity 0..1.", min=0, max=1, step=0.05),
    "baseline_color": _f("baseline_color", "Baseline color", Kind.COLOR, G_COLORS,
                         "X-axis baseline color #RRGGBB."),
    "baseline_alpha": _f("baseline_alpha", "Baseline alpha", Kind.FLOAT, G_COLORS,
                         "Baseline opacity 0..1.", min=0, max=1, step=0.05),
    "show_values": _f("show_values", "Show values", Kind.BOOL, G_TEXT,
                      "Render numeric values on/under bars."),
    "value_pos": _f("value_pos", "Value position", Kind.ENUM, G_TEXT,
                    "Where to place bar numeric values.",
                    choices=("inside_bottom", "top", "below", "none"),
                    choice_labels=("Inside bottom", "Top", "Below", "None"), string=True),
    "value_size": _f("value_size", "Value font size", Kind.FLOAT, G_TEXT,
                     "Font size for bar values.", min=6, max=24, step=0.5),
    "value_color": _f("value_color", "Value color", Kind.COLOR, G_COLORS,
                      "Bar value text color #RRGGBB."),
    "show_labels": _f("show_labels", "Show labels", Kind.BOOL, G_TEXT,
                      "Render category/date labels below baseline."),
    "label_step": _f("label_step", "Label step", Kind.INT, G_TEXT,
                     "Label interval (0 = auto-fit).", min=0, max=14),
}


# ── per-type property lists (ordered; same as legacy WIDGET_TYPE_FIELDS) ──

TYPE_PROPS = {
    "background": ["view", "group", "draw_me", "x", "y", "w", "h", "radius", "border_width",
                   "bg", "border", "click", "click_view", "header", "expand", "drag"],
    "text":       ["view", "group", "draw_me", "x", "y", "font", "size", "slant", "weight", "align",
                   "text", "color", "wrap_width", "wrap_dic",
                   "click", "click_view", "header", "expand", "drag"],
    "bar":        ["view", "group", "draw_me", "x", "y", "width", "height", "value", "min", "max", "angle",
                   "mode", "blocks", "blocks_width", "sides", "fg", "bg",
                   "click", "click_view", "header", "expand", "drag"],
    "graph":      ["view", "group", "draw_me", "x", "y", "width", "height", "value", "min", "max", "autoscale",
                   "angle", "key", "graph_type", "line_width", "border_width", "grid",
                   "grid_steps", "fg", "bg", "border", "grid_color",
                   "click", "click_view", "header", "expand", "drag"],
    "ring":       ["view", "group", "draw_me", "x", "y", "radius", "thickness", "value", "min", "max",
                   "sectors", "mode", "sides", "start_angle", "end_angle",
                   "sector_size", "alarm_color", "alarm_alpha", "fg", "bg",
                   "click", "click_view", "header", "expand", "drag"],
    "line":       ["view", "group", "draw_me", "x1", "y1", "x2", "y2", "thickness",
                   "style_type", "dash", "dash_on", "dash_off", "dot_on",
                   "dot_off", "fg", "click", "click_view", "header", "expand", "drag"],
    "clock":      ["view", "group", "draw_me", "x", "y", "radius",
                   "show_ticks", "show_numbers", "show_seconds",
                   "tick_width_hour", "tick_width_minute",
                   "number_size", "number_radius",
                   "hour_hand_width", "minute_hand_width", "second_hand_width",
                   "center_radius",
                   "bg", "border", "tick_color", "number_color",
                   "hour_color", "minute_color", "second_color", "center_color",
                   "click", "click_view", "header", "expand", "drag"],
    "calendar":   ["view", "group", "draw_me", "x", "y", "cell_w", "row_h", "font", "size",
                   "weeknum_size", "popup_size",
                   "color_month", "color_weekdays", "color_days",
                   "color_today", "color_outside", "color_weeknums", "color_popup",
                   "show_weeknums", "click", "click_view", "header", "expand", "drag"],
    "image":      ["view", "group", "draw_me", "x", "y", "width", "height", "path", "alpha",
                   "radius", "scale_mode", "shape", "rotate",
                   "crop", "tint", "tint_alpha", "click", "click_view", "header", "expand", "drag"],
    "svg":        ["view", "group", "draw_me", "x", "y", "w", "h", "path", "alpha",
                   "radius", "shape", "rotate", "tint", "tint_alpha",
                   "click", "click_view", "header", "expand", "drag"],
    "arc":        ["view", "group", "draw_me", "x", "y", "radius", "segments",
                   "arc_color", "arc_alpha", "arc_width",
                   "horizon", "horizon_color",
                   "click", "click_view", "header", "expand", "drag"],
    "sunburst":   ["view", "group", "draw_me", "x", "y",
                   "inner_radius", "ring_width", "ring_gap", "slice_gap",
                   "max_depth", "start_angle", "sweep_angle", "min_angle",
                   "show_continued", "show_subtips", "center_label", "center_sublabel",
                   "center_font", "center_size", "sublabel_size",
                   "color_mode", "depth_fade", "palette",
                   "border_color", "border_alpha", "border_width",
                   "center_bg", "center_bg_alpha", "center_border",
                   "center_color", "sublabel_color", "continued_color", "continued_alpha",
                   "interactive", "hover_highlight", "scroll_zoom",
                   "min_depth_limit", "max_depth_limit", "reset_on_window_leave",
                   "data", "on_drill", "on_click", "on_hover",
                   "click", "click_view", "header", "expand", "drag"],
    "treemap":    ["view", "group", "draw_me", "x", "y", "w", "h",
                   "layout", "padding", "min_width", "min_height", "max_depth",
                   "header_height", "show_tooltip",
                   "font", "label_size", "sublabel_size", "text_padding",
                   "color_mode", "depth_fade", "palette",
                   "border_color", "border_alpha", "border_width",
                   "label_color", "sublabel_color",
                   "interactive", "hover_highlight", "scroll_zoom",
                   "min_depth_limit", "max_depth_limit", "reset_on_window_leave",
                   "data", "on_drill", "on_click", "on_hover",
                   "click", "click_view", "header", "expand", "drag"],
    "barchart":   ["view", "group", "draw_me", "x", "y", "w", "h",
                   "autoscale", "min_value", "max_value",
                   "cluster_gap", "bar_gap", "bar_radius", "zero_height",
                   "show_grid", "grid_steps", "show_tooltip",
                   "font", "show_values", "value_pos", "value_size",
                   "show_labels", "label_size", "label_step",
                   "palette", "bar_color", "bar_alpha",
                   "grid_color", "grid_alpha", "baseline_color", "baseline_alpha",
                   "value_color", "label_color",
                   "interactive", "hover_highlight",
                   "data", "on_click", "on_hover",
                   "click", "click_view", "header", "expand", "drag"],
}

# ── per-type defaults (legacy WIDGET_DEFAULTS) ──

TYPE_DEFAULTS = {
    "background": {"x": 0, "y": 0, "w": 0, "h": 0, "radius": 12, "border_width": 2},
    "text":       {"x": 20, "y": 10, "font": "Mono", "size": 12, "text": "New text"},
    "bar":        {"x": 50, "y": 10, "width": 220, "height": 12, "value": "${cpu}", "max": 100},
    "graph":      {"x": 20, "y": 10, "width": 360, "height": 40, "value": "${cpu}", "max": 100},
    "ring":       {"x": 200, "y": 50, "radius": 35, "thickness": 8, "value": "${cpu}", "max": 100,
                   "sectors": 6, "mode": "ring", "sides": 6},
    "line":       {"x1": 20, "y1": 15, "x2": 380, "y2": 15, "thickness": 2},
    "clock":      {"x": 200, "y": 80, "radius": 60, "show_seconds": True},
    "calendar":   {"x": 20, "y": 10, "cell_w": 48, "row_h": 22, "font": "Mono", "size": 10,
                   "weeknum_size": 16, "popup_size": 17, "show_weeknums": True},
    "image":      {"x": 20, "y": 10, "width": 48, "height": 48, "path": ""},
    "svg":        {"x": 20, "y": 10, "w": 48, "h": 48, "path": ""},
    "arc":        {"x": 200, "y": 80, "radius": 80, "segments": 20,
                   "arc_color": "#a1a9b1", "arc_alpha": 0.4, "arc_width": 2,
                   "horizon": True, "horizon_color": "#4a4d52"},
    "sunburst":   {"x": 40, "y": 40, "inner_radius": 48, "ring_width": 28, "ring_gap": 2,
                   "slice_gap": 1.5, "max_depth": 4, "start_angle": -90, "sweep_angle": 360,
                   "min_angle": 0.03, "show_continued": True, "show_subtips": True,
                   "center_font": "Sans", "center_size": 14, "sublabel_size": 10,
                   "color_mode": "baobab", "depth_fade": 0.30,
                   "palette": "{\"#ef2929\", \"#f57900\", \"#edd400\", \"#73d216\", \"#3465a4\", \"#75507b\"}",
                   "border_color": "#1b1e20", "border_alpha": 0.70, "border_width": 1.0,
                   "center_bg": "#0f1520", "center_bg_alpha": 0.80, "center_border": "#5cc8ff",
                   "center_color": "#fcfcfc", "sublabel_color": "#a1a9b1",
                   "continued_color": "#9aa6b2", "continued_alpha": 0.75,
                   "interactive": True, "hover_highlight": True, "scroll_zoom": True,
                   "min_depth_limit": 1, "max_depth_limit": 5, "reset_on_window_leave": False,
                   "data": "function() return { center_label = \"100%\", children = { { label = \"A\", value = 60 }, { label = \"B\", value = 40 } } } end"},
    "treemap":    {"x": 20, "y": 20, "w": 380, "h": 300, "layout": "slice",
                   "padding": 6, "min_width": 3, "min_height": 3, "max_depth": 5,
                   "header_height": 0, "show_tooltip": True,
                   "font": "Sans", "label_size": 11, "sublabel_size": 9.5, "text_padding": 3,
                   "color_mode": "baobab", "depth_fade": 0.30,
                   "palette": "{\"#ef2929\", \"#f57900\", \"#edd400\", \"#73d216\", \"#3465a4\", \"#75507b\"}",
                   "border_color": "#1b1e20", "border_alpha": 0.20, "border_width": 1.0,
                   "label_color": "#fcfcfc", "sublabel_color": "#dce3ea",
                   "interactive": True, "hover_highlight": True, "scroll_zoom": True,
                   "min_depth_limit": 1, "max_depth_limit": 6, "reset_on_window_leave": False,
                   "data": "function() return { center_label = \"100%\", children = { { label = \"A\", value = 60 }, { label = \"B\", value = 40 } } } end"},
    "barchart":   {"x": 20, "y": 20, "w": 380, "h": 160, "autoscale": True,
                   "min_value": 0, "max_value": 100, "cluster_gap": 6, "bar_gap": 2,
                   "bar_radius": 3, "zero_height": 2, "show_grid": True, "grid_steps": 4,
                   "show_tooltip": True, "font": "Sans", "show_values": True,
                   "value_pos": "inside_bottom", "value_size": 9.5,
                   "show_labels": True, "label_size": 9, "label_step": 0,
                   "palette": "{\"#3daee9\", \"#f67400\", \"#27ae60\", \"#da4453\", \"#9b59b6\"}",
                   "bar_alpha": 0.92, "grid_color": "#9aa6b2", "grid_alpha": 0.16,
                   "baseline_color": "#9aa6b2", "baseline_alpha": 0.40,
                   "value_color": "#fcfcfc", "label_color": "#a1a9b1",
                   "interactive": True, "hover_highlight": True,
                   "data": "function() return { { label = \"A\", value = 12 }, { label = \"B\", value = 45 }, { label = \"C\", value = 28 } } end"},
}

# ── widget type display labels ──

TYPE_LABELS = {
    "background": "Background",
    "text": "Text",
    "bar": "Bar",
    "graph": "Graph",
    "ring": "Ring",
    "line": "Line",
    "clock": "Clock",
    "calendar": "Calendar",
    "image": "Image",
    "svg": "SVG",
    "arc": "Arc",
    "sunburst": "Sunburst",
    "treemap": "Treemap",
    "barchart": "BarChart",
}

# ── legacy canonical ordering for leftover/extra fields ──

FIELD_ORDER = ["view", "group", "draw_me", "x", "y", "x1", "y1", "x2", "y2", "w", "h", "width",
               "height", "radius", "thickness", "size", "font", "weight",
               "max", "value", "text", "fg", "bg", "border", "border_width",
               "dash", "style_type", "path", "segments",
               "arc_color", "arc_alpha", "arc_width", "horizon", "horizon_color",
               "click", "click_view"]

# ── per-type field overrides (shared templates with type-specific choices) ──

TYPE_OVERRIDES = {
    "bar": {
        "mode": _f("mode", "Mode", Kind.ENUM, G_APPEARANCE,
                   "Bar rendering mode.",
                   choices=("smooth", "block", "dot", "polygon"),
                   choice_labels=("Smooth", "Block", "Dot", "Polygon"),
                   string=True),
    },
    "sunburst": {
        "center_color": _f("center_color", "Center text color", Kind.COLOR, G_COLORS,
                           "Center main label color #RRGGBB."),
    },
    "barchart": {
        "grid_color": _f("grid_color", "Grid color", Kind.COLOR, G_COLORS,
                         "Grid line color #RRGGBB."),
    },
}


def _build_specs():
    from dataclasses import replace
    result = {}
    for wtype, keys in TYPE_PROPS.items():
        defs = TYPE_DEFAULTS.get(wtype, {})
        overrides = TYPE_OVERRIDES.get(wtype, {})
        props = tuple(
            replace(overrides.get(k, FIELD_TEMPLATES[k]), default=defs.get(k))
            for k in keys)
        result[wtype] = WidgetSpec(type=wtype, label=TYPE_LABELS.get(wtype, wtype),
                                   props=props)
    return result


WIDGET_SPECS = _build_specs()


# ── public API ──

def widgets():
    return [WIDGET_SPECS[t] for t in TYPE_PROPS]

def widget_types():
    return list(TYPE_PROPS)

def props_for(wtype):
    spec = WIDGET_SPECS.get(wtype)
    return list(spec.props) if spec else []

def spec_for(key):
    return FIELD_TEMPLATES.get(key)

def defaults_for(wtype):
    spec = WIDGET_SPECS.get(wtype)
    return dict(spec.defaults()) if spec else {}

def field_order():
    order = list(FIELD_ORDER)
    seen = set(order)
    for wtype in TYPE_PROPS:
        for key in TYPE_PROPS[wtype]:
            if key not in seen:
                seen.add(key)
                order.append(key)
    return order

def string_fields():
    return frozenset(k for k, t in FIELD_TEMPLATES.items() if t.string)
