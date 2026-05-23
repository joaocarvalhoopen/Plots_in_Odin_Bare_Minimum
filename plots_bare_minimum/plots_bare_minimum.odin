package odinplot

import "core:fmt"
import "core:math"
import "core:strings"
import "core:strconv"
import image "vendor:stb/image"

// Types

Plot_Error :: enum {

	None,
	Invalid_Dimensions,
	Mismatched_Slices,
	Empty_Data,
	File_Write_Failed,
}

Theme_Mode :: enum {

	Light,
	Dark,
	Custom,
}

Color :: [ 4 ]u8 // R, G, B, A

Marker_Type :: enum {

	Line,
	Dot,
	Cross,
	Both,
}

Plot_Type :: enum {

	Standard,
	Elevation,
	Histogram,
}

Theme :: struct {

	background : Color,
	axis       : Color,
	grid       : Color,
	text       : Color,
	zero_axis  : Color, // colour of axes drawn through the origin ( when 0 is in range )
}

Trace :: struct {

	name   : string,
	x      : [ ]f64,
	y      : [ ]f64,
	color  : Color,
	marker : Marker_Type,
}

Plot :: struct {

	width          : int,
	height         : int,

	// Margins around the plotting area ( pixels ).
	margin_left    : int,
	margin_right   : int,
	margin_top     : int,
	margin_bottom  : int,

	theme          : Theme,
	type           : Plot_Type,

	// Titles / labels.
	title          : string,
	x_label        : string,
	y_label        : string,

	// Toggles.
	show_grid      : bool,
	show_legend    : bool,
	show_zero_axes : bool, // draw cross-hair axes through ( 0, 0 ) when in range

	// Scale for all non-title text ( ticks, axis labels, legend ). 1, 2 or 3.
	text_scale     : int,

	// When true ( default ) margins are computed automatically on each render
	// to fit title / axis labels / legend at the current text scale.
	// Calling set_margins disables it.
	auto_margins   : bool,

	// Manual axis ranges (used only when *_manual is true).
	min_x_manual   : bool,
    min_x_user     : f64,

    max_x_manual   : bool,
	max_x_user     : f64,

	min_y_manual   : bool,
    min_y_user     : f64,

    max_y_manual   : bool,
    max_y_user     : f64,

	// Standard plot data
	traces         : [ dynamic ]Trace,
	min_x          : f64,
	max_x          : f64,

	min_y          : f64,
	max_y          : f64,

	// Elevation plot data
	z_data         : [ ]f64,
	grid_w         : int,
	grid_h         : int,
	min_z          : f64,
	max_z          : f64,

	// Histogram data ( owned by the Plot, freed on destroy_plot ).
	hist_name      : string,
	hist_color     : Color,
	hist_bin_edges : [ ]f64, // len = num_bins + 1
	hist_counts    : [ ]int, // len = num_bins
}

// Pre defined themes

THEME_DARK :: Theme {

	background = {  30,  30,  34, 255 },
	axis       = { 200, 200, 200, 255 },
	grid       = {  60,  60,  65, 255 },
	text       = { 240, 240, 240, 255 },
	zero_axis  = { 150, 150, 160, 255 },
}

THEME_LIGHT :: Theme {

	background = { 250, 250, 250, 255 },
	axis       = {  50,  50,  50, 255 },
	grid       = { 220, 220, 220, 255 },
	text       = {  20,  20,  20, 255 },
	zero_axis  = { 100, 100, 100, 255 },
}

// A default categorical palette used by add_trace when no colour is supplied
// ( call add_trace_auto for that ). Useful for many traces.
DEFAULT_PALETTE := [ ? ]Color{

	{ 200,  40,  40, 255 }, // red
	{  40, 100, 220, 255 }, // blue
	{  40, 170,  70, 255 }, // green
	{ 220, 150,  30, 255 }, // orange
	{ 160,  70, 200, 255 }, // purple
	{  30, 180, 180, 255 }, // teal
	{ 200,  80, 150, 255 }, // pink
	{ 120, 120,  30, 255 }, // olive
}

// Public API

create_plot :: proc ( width : int,
	                 height : int,
					 mode   : Theme_Mode = .Dark ) ->
                    ( Plot, Plot_Error ) {

	if width <= 100 || height <= 100 do return Plot{ }, .Invalid_Dimensions

	plot := Plot{

		width          = width,
		height         = height,
		margin_left    = 80,
		margin_right   = 160, // room for legend on the right
		margin_top     = 50,
		margin_bottom  = 60,
		type           = .Standard,
		show_grid      = true,
		show_legend    = true,
		show_zero_axes = true,
		text_scale     = 1,
		auto_margins   = true,
		traces         = make( [ dynamic ]Trace ),
		min_x          = math.F64_MAX,
		max_x          = math.F64_MIN,
		min_y          = math.F64_MAX,
		max_y          = math.F64_MIN,
		min_z          = math.F64_MAX,
		max_z          = math.F64_MIN,
	}

	switch mode {

	case .Light : plot.theme = THEME_LIGHT
	case .Dark  : plot.theme = THEME_DARK
	case .Custom: plot.theme = THEME_DARK
	}

	return plot, .None
}

destroy_plot :: proc ( plot : ^Plot ) {

	delete( plot.traces )
	if plot.hist_bin_edges != nil do delete( plot.hist_bin_edges )
	if plot.hist_counts    != nil do delete( plot.hist_counts )
}

// Returns a slice of `n` evenly spaced points from `start` to `stop`, inclusive.
// The caller owns the returned slice and must `delete` it.
linearspace :: proc ( start : f64,
	                  stop  : f64,
					  n     : int ) ->
                      [ ]f64 {

	out := make( [ ]f64, max( n, 0 ) )
	if n <= 0 do return out
	if n == 1 {

		out[ 0 ] = start
		return out
	}
	step := ( stop - start ) / f64( n - 1 )
	for i in 0 ..< n do out[ i ] = start + f64( i ) * step
	return out
}

// Configuration helper functions

set_title :: proc ( plot  : ^Plot,
	                title : string ) {

	plot.title = title
}

set_axis_labels :: proc ( plot    : ^Plot,
	                      x_label : string,
						  y_label : string ) {

	plot.x_label = x_label
	plot.y_label = y_label
}

set_x_range :: proc ( plot  : ^Plot,
	                  min_x : f64,
					  max_x : f64 ) {

	plot.min_x_manual = true; plot.min_x_user = min_x
	plot.max_x_manual = true; plot.max_x_user = max_x
}

set_y_range :: proc ( plot  : ^Plot,
	                  min_y : f64,
					  max_y : f64 ) {

	plot.min_y_manual = true
    plot.min_y_user   = min_y
	plot.max_y_manual = true
    plot.max_y_user   = max_y
}

set_margins :: proc ( plot                     : ^Plot,
	                  left, right, top, bottom : int ) {

	plot.margin_left   = left
	plot.margin_right  = right
	plot.margin_top    = top
	plot.margin_bottom = bottom
	plot.auto_margins  = false
}

set_show_grid       :: proc ( plot : ^Plot, on : bool ) { plot.show_grid      = on }
set_show_legend     :: proc ( plot : ^Plot, on : bool ) { plot.show_legend    = on }
set_show_zero_axes  :: proc ( plot : ^Plot, on : bool ) { plot.show_zero_axes = on }

// Sets the text size for ticks, axis labels and legend ( the title scales
// independently ). Accepted values: 1 ( default ), 2 ( double ), 3 ( triple ).
// Margins are recomputed automatically at render time, so they grow only
// as much as the chosen text size actually needs.
set_text_scale :: proc ( plot  : ^Plot,
	                     scale : int ) {

	s := scale
	if s < 1 do s = 1
	if s > 3 do s = 3
	plot.text_scale = s
}

// Data input

add_trace :: proc ( plot   : ^Plot,
	                name   : string,
				    x      : [ ]f64,
				    y      : [ ]f64,
					color  : Color,
				    marker : Marker_Type = .Line ) ->
                    Plot_Error {

	if len( x ) != len( y ) do return .Mismatched_Slices
	if len( x ) == 0 do return .Empty_Data

	plot.type = .Standard
	for i in 0 ..< len( x ) {

		if x[ i ] < plot.min_x do plot.min_x = x[ i ]
		if x[ i ] > plot.max_x do plot.max_x = x[ i ]
		if y[ i ] < plot.min_y do plot.min_y = y[ i ]
		if y[ i ] > plot.max_y do plot.max_y = y[ i ]
	}
	append( & plot.traces, Trace{ name, x, y, color, marker } )
	return .None
}

// Same as add_trace but picks a colour from the default palette.
add_trace_auto :: proc ( plot   : ^Plot,
	                     name   : string,
						 x      : [ ]f64,
						 y      : [ ]f64,
						 marker : Marker_Type = .Line ) ->
                         Plot_Error {

	c := DEFAULT_PALETTE[ len( plot.traces ) % len( DEFAULT_PALETTE ) ]
	return add_trace( plot, name, x, y, c, marker )
}

add_elevation :: proc ( plot   : ^Plot,
	                    z_data : [ ]f64,
						grid_w : int,
					    grid_h : int ) ->
                        Plot_Error {

	if len( z_data ) != grid_w * grid_h do return .Mismatched_Slices
	if len( z_data ) == 0 do return .Empty_Data

	plot.type   = .Elevation
	plot.z_data = z_data
	plot.grid_w = grid_w
	plot.grid_h = grid_h

	for z in z_data {

		if z < plot.min_z do plot.min_z = z
		if z > plot.max_z do plot.max_z = z
	}

	return .None
}

// Computes a histogram of `data` with `num_bins` equal-width bins between
// data's min and max ( or [ range_min, range_max ] when provided manually via
// set_x_range ).  The plot becomes a Histogram plot.
add_histogram :: proc ( plot     : ^Plot,
	                    name     : string,
						data     : [ ]f64,
					    num_bins : int,
                        color    : Color = Color{ 80, 140, 220, 255 } ) ->
                        Plot_Error {

	if len( data ) == 0 do return .Empty_Data
	if num_bins <= 0 do return .Invalid_Dimensions

	plot.type       = .Histogram
	plot.hist_name  = name
	plot.hist_color = color

	// Determine bin range.
	lo, hi: f64
	if plot.min_x_manual && plot.max_x_manual {

		lo = plot.min_x_user; hi = plot.max_x_user
	} else {

		lo =  math.F64_MAX
		hi = -math.F64_MAX
		for v in data {

			if v < lo do lo = v
			if v > hi do hi = v
		}
	}
	if hi <= lo do hi = lo + 1.0

	// Allocate / re-allocate bin storage.
	if plot.hist_bin_edges != nil do delete( plot.hist_bin_edges )
	if plot.hist_counts    != nil do delete( plot.hist_counts )
	plot.hist_bin_edges = make( [ ]f64, num_bins + 1 )
	plot.hist_counts    = make( [ ]int, num_bins )

	width := ( hi - lo ) / f64( num_bins )
	for i in 0 ..= num_bins do plot.hist_bin_edges[ i ] = lo + f64( i ) * width

	for v in data {

		if v < lo || v > hi do continue
		idx := int( ( v - lo ) / width )
		if idx >= num_bins do idx = num_bins - 1
		if idx < 0         do idx = 0
		plot.hist_counts[ idx ] += 1
	}

	// Auto-fit axes ( unless the user has set them ).
	plot.min_x = lo
    plot.max_x = hi
	plot.min_y = 0
	max_c := 0
	for c in plot.hist_counts do if c > max_c do max_c = c
	plot.max_y = f64( max_c )
	return .None
}

// Save the plot to a image format

save_png :: proc ( plot     : ^Plot,
	               filename : string ) ->
                   Plot_Error {

	pixels := render_to_buffer( plot )
	defer delete( pixels )

	c_name := strings.clone_to_cstring( filename )
    defer delete( c_name )
	res := image.write_png( c_name, i32( plot.width ), i32( plot.height ), 4,
		raw_data( pixels ), i32( plot.width * 4 ) )
	return res != 0 ? .None : .File_Write_Failed
}

save_jpg :: proc ( plot     : ^Plot,
	               filename : string,
				   quality  : i32 = 90 ) ->
                   Plot_Error {

	pixels := render_to_buffer( plot )
	defer delete( pixels )

	c_name := strings.clone_to_cstring( filename )
    defer delete( c_name )
	res := image.write_jpg( c_name, i32( plot.width ), i32( plot.height ), 4,
		raw_data( pixels ), quality )
	return res != 0 ? .None : .File_Write_Failed
}

// Internal BITMAP FONT ( 5 x 7 )
// Public-domain style 5x7 font, columns left-to-right, bit 0 = top row.

FONT_W :: 5
FONT_H :: 7

@(private)
FONT5x7 := [95][5]u8{
	{0x00,0x00,0x00,0x00,0x00}, // ' '
	{0x00,0x00,0x5F,0x00,0x00}, // !
	{0x00,0x07,0x00,0x07,0x00}, // "
	{0x14,0x7F,0x14,0x7F,0x14}, // #
	{0x24,0x2A,0x7F,0x2A,0x12}, // $
	{0x23,0x13,0x08,0x64,0x62}, // %
	{0x36,0x49,0x55,0x22,0x50}, // &
	{0x00,0x05,0x03,0x00,0x00}, // '
	{0x00,0x1C,0x22,0x41,0x00}, // (
	{0x00,0x41,0x22,0x1C,0x00}, // )
	{0x14,0x08,0x3E,0x08,0x14}, // *
	{0x08,0x08,0x3E,0x08,0x08}, // +
	{0x00,0x50,0x30,0x00,0x00}, // ,
	{0x08,0x08,0x08,0x08,0x08}, // -
	{0x00,0x60,0x60,0x00,0x00}, // .
	{0x20,0x10,0x08,0x04,0x02}, // /
	{0x3E,0x51,0x49,0x45,0x3E}, // 0
	{0x00,0x42,0x7F,0x40,0x00}, // 1
	{0x42,0x61,0x51,0x49,0x46}, // 2
	{0x21,0x41,0x45,0x4B,0x31}, // 3
	{0x18,0x14,0x12,0x7F,0x10}, // 4
	{0x27,0x45,0x45,0x45,0x39}, // 5
	{0x3C,0x4A,0x49,0x49,0x30}, // 6
	{0x01,0x71,0x09,0x05,0x03}, // 7
	{0x36,0x49,0x49,0x49,0x36}, // 8
	{0x06,0x49,0x49,0x29,0x1E}, // 9
	{0x00,0x36,0x36,0x00,0x00}, // :
	{0x00,0x56,0x36,0x00,0x00}, // ;
	{0x00,0x08,0x14,0x22,0x41}, // <
	{0x14,0x14,0x14,0x14,0x14}, // =
	{0x41,0x22,0x14,0x08,0x00}, // >
	{0x02,0x01,0x51,0x09,0x06}, // ?
	{0x32,0x49,0x79,0x41,0x3E}, // @
	{0x7E,0x11,0x11,0x11,0x7E}, // A
	{0x7F,0x49,0x49,0x49,0x36}, // B
	{0x3E,0x41,0x41,0x41,0x22}, // C
	{0x7F,0x41,0x41,0x22,0x1C}, // D
	{0x7F,0x49,0x49,0x49,0x41}, // E
	{0x7F,0x09,0x09,0x01,0x01}, // F
	{0x3E,0x41,0x41,0x51,0x32}, // G
	{0x7F,0x08,0x08,0x08,0x7F}, // H
	{0x00,0x41,0x7F,0x41,0x00}, // I
	{0x20,0x40,0x41,0x3F,0x01}, // J
	{0x7F,0x08,0x14,0x22,0x41}, // K
	{0x7F,0x40,0x40,0x40,0x40}, // L
	{0x7F,0x02,0x04,0x02,0x7F}, // M
	{0x7F,0x04,0x08,0x10,0x7F}, // N
	{0x3E,0x41,0x41,0x41,0x3E}, // O
	{0x7F,0x09,0x09,0x09,0x06}, // P
	{0x3E,0x41,0x51,0x21,0x5E}, // Q
	{0x7F,0x09,0x19,0x29,0x46}, // R
	{0x46,0x49,0x49,0x49,0x31}, // S
	{0x01,0x01,0x7F,0x01,0x01}, // T
	{0x3F,0x40,0x40,0x40,0x3F}, // U
	{0x1F,0x20,0x40,0x20,0x1F}, // V
	{0x7F,0x20,0x18,0x20,0x7F}, // W
	{0x63,0x14,0x08,0x14,0x63}, // X
	{0x03,0x04,0x78,0x04,0x03}, // Y
	{0x61,0x51,0x49,0x45,0x43}, // Z
	{0x00,0x00,0x7F,0x41,0x41}, // [
	{0x02,0x04,0x08,0x10,0x20}, // backslash
	{0x41,0x41,0x7F,0x00,0x00}, // ]
	{0x04,0x02,0x01,0x02,0x04}, // ^
	{0x40,0x40,0x40,0x40,0x40}, // _
	{0x00,0x01,0x02,0x04,0x00}, // `
	{0x20,0x54,0x54,0x54,0x78}, // a
	{0x7F,0x48,0x44,0x44,0x38}, // b
	{0x38,0x44,0x44,0x44,0x20}, // c
	{0x38,0x44,0x44,0x48,0x7F}, // d
	{0x38,0x54,0x54,0x54,0x18}, // e
	{0x08,0x7E,0x09,0x01,0x02}, // f
	{0x08,0x14,0x54,0x54,0x3C}, // g
	{0x7F,0x08,0x04,0x04,0x78}, // h
	{0x00,0x44,0x7D,0x40,0x00}, // i
	{0x20,0x40,0x44,0x3D,0x00}, // j
	{0x00,0x7F,0x10,0x28,0x44}, // k
	{0x00,0x41,0x7F,0x40,0x00}, // l
	{0x7C,0x04,0x18,0x04,0x78}, // m
	{0x7C,0x08,0x04,0x04,0x78}, // n
	{0x38,0x44,0x44,0x44,0x38}, // o
	{0x7C,0x14,0x14,0x14,0x08}, // p
	{0x08,0x14,0x14,0x18,0x7C}, // q
	{0x7C,0x08,0x04,0x04,0x08}, // r
	{0x48,0x54,0x54,0x54,0x20}, // s
	{0x04,0x3F,0x44,0x40,0x20}, // t
	{0x3C,0x40,0x40,0x20,0x7C}, // u
	{0x1C,0x20,0x40,0x20,0x1C}, // v
	{0x3C,0x40,0x30,0x40,0x3C}, // w
	{0x44,0x28,0x10,0x28,0x44}, // x
	{0x0C,0x50,0x50,0x50,0x3C}, // y
	{0x44,0x64,0x54,0x4C,0x44}, // z
	{0x00,0x08,0x36,0x41,0x00}, // {
	{0x00,0x00,0x7F,0x00,0x00}, // |
	{0x00,0x41,0x36,0x08,0x00}, // }
	{0x08,0x04,0x08,0x10,0x08}, // ~
}

// Internal - Drawing primitives

@(private)
set_pixel :: proc ( pixels     : ^[ ]Color,
	                w, h, x, y : int,
					c          : Color ) {

	if x >= 0 && x < w && y >= 0 && y < h {

		pixels[ y * w + x ] = c
	}
}

@(private)
draw_line :: proc ( pixels               : ^[ ]Color,
	                w, h, x0, y0, x1, y1 : int,
				    c                    : Color ) {

	dx := abs( x1 - x0 )
    dy := -abs( y1 - y0 )
	sx := x0 < x1 ? 1 : -1
    sy := y0 < y1 ? 1 : -1
	err := dx + dy
	cx, cy := x0, y0
	for {

		set_pixel( pixels, w, h, cx, cy, c )
		if cx == x1 && cy == y1 do break
		e2 := 2 * err
		if e2 >= dy { err += dy; cx += sx }
		if e2 <= dx { err += dx; cy += sy }
	}
}

@(private)
draw_hline :: proc ( pixels          : ^[ ]Color,
	                 w, h, x0, x1, y : int,
					 c               : Color ) {

	a := min( x0, x1 )
    b := max( x0, x1 )
	for x in a ..= b do set_pixel( pixels, w, h, x, y, c )
}

@(private)
draw_vline :: proc ( pixels          : ^[ ]Color,
	                 w, h, x, y0, y1 : int,
					 c               : Color ) {

	a := min( y0, y1 )
    b := max( y0, y1 )
	for y in a ..= b do set_pixel( pixels, w, h, x, y, c )
}

@(private)
draw_dashed_hline :: proc ( pixels          :  ^[ ]Color,
	                        w, h, x0, x1, y : int,
						    c               : Color,
							dash            : int = 4 ) {

	a := min( x0, x1 )
    b := max( x0, x1 )
	for x in a ..= b {

		if ( ( x - a ) / dash ) % 2 == 0 do set_pixel( pixels, w, h, x, y, c )
	}
}

@(private)
draw_dashed_vline :: proc ( pixels          : ^[ ]Color,
	                        w, h, x, y0, y1 : int,
							c               : Color,
						    dash            : int = 4 ) {

	a := min( y0, y1 )
    b := max( y0, y1 )
	for y in a ..= b {

		if ( ( y - a ) / dash ) % 2 == 0 do set_pixel( pixels, w, h, x, y, c )
	}
}

@(private)
draw_cross :: proc ( pixels     : ^[ ]Color,
	                 w, h, x, y : int,
					 c          : Color ) {

	r := 3
	draw_line( pixels, w, h, x - r, y - r, x + r, y + r, c )
	draw_line( pixels, w, h, x - r, y + r, x + r, y - r, c )
}

@(private)
draw_dot :: proc ( pixels     : ^[ ]Color,
	               w, h, x, y : int,
				   c          : Color ) {

	r := 2
	for dy in -r ..= r {

		for dx in -r ..= r {

			if dx * dx + dy * dy <= r * r {

				set_pixel( pixels, w, h, x + dx, y + dy, c )
			}
		}
	}
}

@(private)
draw_rect_outline :: proc ( pixels               : ^[ ]Color,
	                        w, h, x0, y0, x1, y1 : int,
							c                    : Color ) {

	draw_hline( pixels, w, h, x0, x1, y0, c )
	draw_hline( pixels, w, h, x0, x1, y1, c )
	draw_vline( pixels, w, h, x0, y0, y1, c )
	draw_vline( pixels, w, h, x1, y0, y1, c )
}

@(private)
draw_rect_fill :: proc ( pixels               : ^[ ]Color,
	                     w, h, x0, y0, x1, y1 : int,
						 c                    : Color ) {

	for y in y0 ..= y1 do for x in x0 ..= x1 do set_pixel( pixels, w, h, x, y, c )
}

// Text drawing

// scale: 1 => 5x7, 2 => 10x14, etc.
@(private)
draw_char :: proc ( pixels     : ^[ ]Color,
	                w, h, x, y : int,
					ch         : rune,
				    c          : Color,
				    scale      : int = 1 ) {

	idx : int = -1
	if ch >= 32 && ch < 127 do idx = int( ch ) - 32
	if idx < 0 do idx = int( '?' ) - 32
	glyph := FONT5x7[ idx ]
	for col in 0 ..< FONT_W {

		bits := glyph[ col ]

		for row in 0 ..< FONT_H {

			if ( bits >> u8( row ) ) & 1 == 1 {

				if scale == 1 {

					set_pixel( pixels, w, h, x + col, y + row, c )
				} else {

					px := x + col * scale
					py := y + row * scale
					for dy in 0 ..< scale do for dx in 0 ..< scale {

						set_pixel( pixels, w, h, px + dx, py + dy, c )
					}
				}
			}
		}
	}
}

@(private)
text_width :: proc ( s     : string,
	                 scale : int = 1 ) ->
                     int {

	return len( s ) * ( FONT_W + 1 ) * scale - scale // last char has no trailing space
}

@(private)
text_height :: proc ( scale : int = 1 ) ->
                      int {

	return FONT_H * scale
}

@(private)
draw_text :: proc ( pixels     : ^[ ]Color,
	                w, h, x, y : int,
					s          : string,
				    c          : Color,
					scale      : int = 1 ) {

	cx := x
	for r in s {

		draw_char( pixels, w, h, cx, y, r, c, scale )
		cx += ( FONT_W + 1 ) * scale
	}
}

// Draws text rotated 90 degrees counter-clockwise ( reads bottom-to-top ).
@(private)
draw_text_vertical :: proc ( pixels      : ^[ ]Color,
	                         w, h, x, y  : int,
							 s           : string,
							 c           : Color,
							 scale       : int = 1 ) {

	// We render each glyph manually with column / row swapped.
	cy := y
	for r in s {

		idx : int = -1
		if r >= 32 && r < 127 do idx = int( r ) - 32
		if idx < 0 do idx = int( '?' ) - 32
		glyph := FONT5x7[ idx ]
		for col in 0 ..< FONT_W {

			bits := glyph[ col ]
			for row in 0 ..< FONT_H {

				if ( bits >> u8( row ) ) & 1 == 1 {

					// rotated -90: new_x = x + row, new_y = cy - col
					px := x + row * scale
					py := cy - col * scale
					for dy in 0 ..< scale do for dx in 0 ..< scale {

						set_pixel( pixels, w, h, px + dx, py + dy, c )
					}
				}
			}
		}
		cy -= ( FONT_W + 1 ) * scale
	}
}

// Axis / Ticks

// Computes a "nice" tick step. Returns step size such that approx `target`
// ticks fit between min and max.
@(private)
nice_step :: proc ( range  : f64,
	                target : int ) ->
                    f64 {

	if range <= 0 do return 1.0
	raw := range / f64( max( target, 1 ) )
	exp := math.floor( math.log10( raw ) )
	pow10 := math.pow( 10.0, exp )
	frac := raw / pow10
	nice: f64
	switch {
	case frac < 1.5:  nice = 1
	case frac < 3.5:  nice = 2
	case frac < 7.5:  nice = 5
	case:             nice = 10
	}
	return nice * pow10
}

// Formats a number for axis labels, trying to keep it short.
@(private)
format_tick :: proc ( v    : f64,
	                  step : f64 ) ->
                      string {

	// Snap small values to 0 to avoid -0 / 1e-17 artifacts.
	val := v
	if math.abs( val ) < step * 1e-6 do val = 0

	// Pick decimals based on the magnitude of `step`.
	decimals: int = 0
	if step < 1 {

		decimals = int( math.ceil( -math.log10( step ) ) )
		decimals = clamp( decimals, 0, 6 )
	}
	buf: [ 32 ]u8
	s := strconv.write_float( buf[ : ], val, 'f', decimals, 64 )
	if len( s ) > 0 && s[ 0 ] == '+' do s = s[ 1 : ]
	return strings.clone( s )
}

@(private)
world_to_screen :: proc ( plot                       : ^Plot,
	                      x                          : f64,
						  y                          : f64,
						  min_x, max_x, min_y, max_y : f64 ) ->
                         ( int, int ) {

	rx := max_x - min_x
    if rx == 0 do rx = 1.0
	ry := max_y - min_y
    if ry == 0 do ry = 1.0
	uw := f64( plot.width  - plot.margin_left - plot.margin_right )
	uh := f64( plot.height - plot.margin_top  - plot.margin_bottom )
	sx := int( ( ( x - min_x ) / rx ) * uw ) + plot.margin_left
	sy := plot.height - plot.margin_bottom - int( ( ( y - min_y ) / ry ) * uh )
	return sx, sy
}

// Internal Colour Map ( Elevation )

@(private)
lerp_color :: proc ( c1, c2 : Color,
	                 t      : f64 ) ->
                     Color {

	return Color{
		u8( f64( c1[ 0 ] ) + ( f64( c2[ 0 ] ) - f64( c1[ 0 ] ) ) * t ),
		u8( f64( c1[ 1 ] ) + ( f64( c2[ 1 ] ) - f64( c1[ 1 ] ) ) * t ),
		u8( f64( c1[ 2 ] ) + ( f64( c2[ 2 ] ) - f64( c1[ 2 ] ) ) * t ),
		255,
	}
}

@(private)
get_elevation_color :: proc ( val, min_val, max_val : f64 ) ->
                              Color {

	if max_val == min_val do return { 0, 255, 0, 255 }
	t := math.clamp( ( val - min_val ) / ( max_val - min_val ), 0.0, 1.0 )
	colors := [ 5 ]Color{

		{ 0, 0, 255, 255 },
		{ 0, 255, 255, 255 },
		{ 0, 255, 0, 255 },
		{ 255, 255, 0, 255 },
		{ 255, 0, 0, 255 },
	}
	scaled := t * 4.0
	idx := int( scaled )
	if idx >= 4 do return colors[ 4 ]
	frac := scaled - f64( idx )
	return lerp_color( colors[ idx ], colors[ idx + 1 ], frac )
}

// Main Renderer

@(private)
compute_auto_margins :: proc ( plot : ^Plot ) {

	ts := plot.text_scale
	ch_w := ( FONT_W + 1 ) * ts       // average char width including 1px gap
	ch_h := FONT_H * ts

	// TOP
	top := 8
	if plot.title != "" {

		top = 8 + FONT_H * 2 + 16
	}
	// For histogram we render an "N=..., bins=..." line just above the frame
	// ( inside the top margin ). Reserve a little extra space for it.
	if plot.type == .Histogram {

		top += ch_h + 4
	}

	// BOTTOM
	// tick_len + gap + tick label height + ( optional ) x_label gap + x_label height
	bottom := 5 * ts + 4 * ts + ch_h + 6
	if plot.x_label != "" {

		// x_label sits at y1 + ( 24 + 14 * ts ); height = ch_h. End = y1 + 24 + 14*ts + ch_h.
		bottom = 24 + 14 * ts + ch_h + 4
	}

	// LEFT
	// tick label width estimate (~7 chars handles "-1234.5")
	tick_label_w := 7 * ch_w
	left := 4 + 5 * ts + 4 * ts + tick_label_w
	if plot.y_label != "" {

		// y label takes one glyph height in width on the far left.
		left += ch_h + 6 * ts
	}

	// RIGHT
	right := 12
	if plot.show_legend {

		max_label_w := 0
		if plot.type == .Histogram {

			if plot.hist_name != "" do max_label_w = text_width( plot.hist_name, ts )
		} else {

			for t in plot.traces {

				w := text_width( t.name, ts )
				if w > max_label_w do max_label_w = w
			}
		}
		if max_label_w > 0 {

			pad := 6 * ts
			swatch_w := 18 * ts
			legend_box_w := pad * 2 + swatch_w + 6 + max_label_w
			right = 12 + legend_box_w + 8 // gap + box + small breathing room
		}
	}
	// Elevation needs room for the colour-bar on the right.
	// render_colorbar places the bar at x1+20 with width bar_w, then needs
	// at least 60*ts pixels of label space after the bar ( see its early-return guard ).
	if plot.type == .Elevation {

		bar_w := 16 * ts
		right = max( right, 20 + bar_w + 60 * ts + 4 )
	}

	plot.margin_left   = left
	plot.margin_right  = right
	plot.margin_top    = top
	plot.margin_bottom = bottom
}

@(private)
render_to_buffer :: proc ( plot : ^Plot ) ->
                           [ ]Color {

	if plot.auto_margins do compute_auto_margins( plot )

	pixels := make( [ ]Color, plot.width * plot.height )

	// 1. Clear background
	for i in 0 ..< len( pixels ) do pixels[ i ] = plot.theme.background

	// Plot area rectangle
	x0 := plot.margin_left
	y0 := plot.margin_top
	x1 := plot.width  - plot.margin_right
	y1 := plot.height - plot.margin_bottom

	// Title
	if plot.title != "" {

		scale := 2
		tw := text_width( plot.title, scale )
		tx := x0 + ( ( x1 - x0 ) - tw ) / 2
		ty := ( plot.margin_top - text_height( scale ) ) / 2
		if ty < 2 do ty = 2
		draw_text( & pixels, plot.width, plot.height, tx, ty, plot.title, plot.theme.text, scale )
	}

	if plot.type == .Elevation {

		render_elevation( plot, & pixels, x0, y0, x1, y1 )
	} else if plot.type == .Histogram {

		render_histogram( plot, & pixels, x0, y0, x1, y1 )
	} else {

		render_standard( plot, & pixels, x0, y0, x1, y1 )
	}

	return pixels
}

@(private)
render_standard :: proc ( plot           : ^Plot,
	                      pixels         : ^[ ]Color,
						  x0, y0, x1, y1 : int ) {

	ts := plot.text_scale
	// Determine ranges ( auto from data, with a small padding; or manual ).
	min_x := plot.min_x_manual ? plot.min_x_user : plot.min_x
	max_x := plot.max_x_manual ? plot.max_x_user : plot.max_x
	min_y := plot.min_y_manual ? plot.min_y_user : plot.min_y
	max_y := plot.max_y_manual ? plot.max_y_user : plot.max_y

	if len( plot.traces ) == 0 {

		min_x, max_x, min_y, max_y = 0, 1, 0, 1
	}

	// Add 5% padding to autoscaled axes for readability
	if !plot.min_x_manual && !plot.max_x_manual {

		dx := max_x - min_x
	    if dx == 0 do dx = 1
		min_x -= dx * 0.02
	    max_x += dx * 0.02
	}
	if !plot.min_y_manual && !plot.max_y_manual {

		dy := max_y - min_y
	    if dy == 0 do dy = 1
		min_y -= dy * 0.05
	    max_y += dy * 0.05
	}

	// Ticks
	approx_x_ticks := max( 2, ( x1 - x0 ) / 100 )
	approx_y_ticks := max( 2, ( y1 - y0 ) / 60 )
	step_x := nice_step( max_x - min_x, approx_x_ticks )
	step_y := nice_step( max_y - min_y, approx_y_ticks )

	first_tx := math.ceil( min_x / step_x ) * step_x
	first_ty := math.ceil( min_y / step_y ) * step_y

	// Grid lines ( behind everything )
	if plot.show_grid {

		tx := first_tx
		for tx <= max_x + step_x * 1e-9 {

			sx, _ := world_to_screen( plot, tx, 0, min_x, max_x, min_y, max_y )
			if sx > x0 && sx < x1 {

				draw_vline( pixels, plot.width, plot.height, sx, y0, y1, plot.theme.grid )
			}

			tx += step_x
		}
		ty := first_ty
		for ty <= max_y + step_y * 1e-9 {

			_, sy := world_to_screen( plot, 0, ty, min_x, max_x, min_y, max_y )
			if sy > y0 && sy < y1 {

				draw_hline( pixels, plot.width, plot.height, x0, x1, sy, plot.theme.grid )
			}

			ty += step_y
		}
	}

	// Bounding box ( frame )
	draw_rect_outline( pixels, plot.width, plot.height, x0, y0, x1, y1, plot.theme.axis )

	// Zero axes ( cross-hair through origin ), supports all 4 quadrants
	if plot.show_zero_axes {

		if 0 > min_x && 0 < max_x {

			sx, _ := world_to_screen( plot, 0, 0, min_x, max_x, min_y, max_y )
			draw_vline( pixels, plot.width, plot.height, sx, y0, y1, plot.theme.zero_axis )
		}
		if 0 > min_y && 0 < max_y {

			_, sy := world_to_screen( plot, 0, 0, min_x, max_x, min_y, max_y )
			draw_hline( pixels, plot.width, plot.height, x0, x1, sy, plot.theme.zero_axis )
		}
	}

	// Tick marks & labels
	tick_len := 5 * ts
	{
		tx := first_tx
		for tx <= max_x + step_x * 1e-9 {

			sx, _ := world_to_screen( plot, tx, 0, min_x, max_x, min_y, max_y )
			if sx >= x0 && sx <= x1 {

				draw_vline( pixels, plot.width, plot.height, sx, y1, y1 + tick_len, plot.theme.axis )
				lbl := format_tick( tx, step_x ); defer delete(lbl)
				lw := text_width( lbl, ts )
				draw_text( pixels, plot.width, plot.height,
					sx - lw / 2, y1 + tick_len + 4 * ts, lbl, plot.theme.text, ts )
			}
			tx += step_x
		}
	}
	{
		ty := first_ty
		for ty <= max_y + step_y * 1e-9 {

			_, sy := world_to_screen( plot, 0, ty, min_x, max_x, min_y, max_y )
			if sy >= y0 && sy <= y1 {

				draw_hline( pixels, plot.width, plot.height, x0 - tick_len, x0, sy, plot.theme.axis )
				lbl := format_tick( ty, step_y ); defer delete( lbl )
				lw := text_width( lbl, ts )
				draw_text( pixels, plot.width, plot.height,
					x0 - tick_len - 4 * ts - lw, sy - text_height( ts ) / 2, lbl, plot.theme.text, ts )
			}
			ty += step_y
		}
	}

	// Axis labels
	if plot.x_label != "" {

		lw := text_width( plot.x_label, ts )
		lx := x0 + ( ( x1 - x0 ) - lw ) / 2
		ly := y1 + ( 24 + 14 * ts )
		if ly + text_height( ts ) > plot.height do ly = plot.height - text_height( ts ) - 2
		draw_text( pixels, plot.width, plot.height, lx, ly, plot.x_label, plot.theme.text, ts )
	}
	if plot.y_label != "" {

		lh := text_width( plot.y_label, ts ) // length along vertical axis
		lx := 4 + 6 * ts
		ly := y0 + ( ( y1 - y0 ) + lh ) / 2
		draw_text_vertical( pixels, plot.width, plot.height, lx, ly, plot.y_label, plot.theme.text, ts )
	}

	// Data traces ( clipped to plot box )
	for trace in plot.traces {

		last_sx, last_sy := -1, -1
		for i in 0 ..< len( trace.x ) {

			sx, sy := world_to_screen( plot, trace.x[ i ], trace.y[ i ], min_x, max_x, min_y, max_y )

			// Skip if both endpoints outside the plot horizontally
			in_box := sx >= x0 && sx <= x1 && sy >= y0 && sy <= y1
			prev_in_box := last_sx >= x0 && last_sx <= x1 && last_sy >= y0 && last_sy <= y1

			if trace.marker == .Line && sx == last_sx && sy == last_sy {

				continue
			}

			if ( trace.marker == .Line || trace.marker == .Both ) && last_sx != -1 {

				if in_box || prev_in_box {

					draw_line( pixels, plot.width, plot.height, last_sx, last_sy, sx, sy, trace.color )
				}
			}

			if in_box {

				if trace.marker == .Dot || trace.marker == .Both {

					draw_dot( pixels, plot.width, plot.height, sx, sy, trace.color )
				} else if trace.marker == .Cross {

					draw_cross( pixels, plot.width, plot.height, sx, sy, trace.color )
				}
			}
			last_sx, last_sy = sx, sy
		}
	}

	// Legend
	if plot.show_legend && len( plot.traces ) > 0 {

		render_legend( plot, pixels, x0, y0, x1, y1 )
	}
}

@(private)
render_legend :: proc ( plot           : ^Plot,
                        pixels         : ^[ ]Color,
                        x0, y0, x1, y1 : int ) {

	ts       := plot.text_scale
	pad      := 6 * ts
	line_h   := text_height( ts ) + 6 * ts
	swatch_w := 18 * ts

	// Compute widest label
	max_label_w := 0
	for t in plot.traces {

		w := text_width( t.name, ts )
		if w > max_label_w do max_label_w = w
	}
	box_w := pad * 2 + swatch_w + 6 + max_label_w
	box_h := pad * 2 + line_h * len( plot.traces )

	// Place legend just to the right of the plotting area
	lx0 := x1 + 12
	ly0 := y0
	if lx0 + box_w > plot.width - 4 {

		// Fallback inside the top-right corner of the plot area
		lx0 = x1 - box_w - 6
		ly0 = y0 + 6
	}
	lx1 := lx0 + box_w
	ly1 := ly0 + box_h

	// Background
	draw_rect_fill( pixels, plot.width, plot.height, lx0, ly0, lx1, ly1, plot.theme.background )
	draw_rect_outline( pixels, plot.width, plot.height, lx0, ly0, lx1, ly1, plot.theme.axis )

	cy := ly0 + pad
	for t in plot.traces {

		// Colour swatch ( small line + marker )
		mid_y := cy + text_height( ts ) / 2
		draw_hline( pixels, plot.width, plot.height, lx0 + pad, lx0 + pad + swatch_w, mid_y, t.color )
		draw_hline( pixels, plot.width, plot.height, lx0 + pad, lx0 + pad + swatch_w, mid_y + 1, t.color )
		if t.marker == .Dot || t.marker == .Both {

			draw_dot( pixels, plot.width, plot.height, lx0 + pad + swatch_w / 2, mid_y, t.color )
		} else if t.marker == .Cross {

			draw_cross( pixels, plot.width, plot.height, lx0 + pad + swatch_w / 2, mid_y, t.color )
		}

		// Label
		draw_text( pixels, plot.width, plot.height,
			lx0 + pad + swatch_w + 6, cy, t.name, plot.theme.text, ts )
		cy += line_h
	}
}

@(private)
render_elevation :: proc ( plot           : ^Plot,
                           pixels         : ^[ ]Color,
                           x0, y0, x1, y1 : int ) {

	ts := plot.text_scale
	usable_w := x1 - x0
	usable_h := y1 - y0
	if usable_w <= 0 || usable_h <= 0 do return

	for sy in 0 ..< usable_h {

		for sx in 0 ..< usable_w {

			gx := int( ( f64( sx ) / f64( usable_w ) ) * f64( plot.grid_w ) )
			gy := int( ( f64( usable_h - 1 - sy ) / f64( usable_h ) ) * f64( plot.grid_h ) )
			gx = math.clamp( gx, 0, plot.grid_w - 1 )
			gy = math.clamp( gy, 0, plot.grid_h - 1 )
			val := plot.z_data[ gy * plot.grid_w + gx ]
			c := get_elevation_color( val, plot.min_z, plot.max_z )
			set_pixel( pixels, plot.width, plot.height, x0 + sx, y0 + sy, c )
		}
	}

	// Frame
	draw_rect_outline( pixels, plot.width, plot.height, x0, y0, x1, y1, plot.theme.axis )

	// Tick labels on X (grid columns) and Y (grid rows)
	approx_x_ticks := max( 2, usable_w / 100 )
	approx_y_ticks := max( 2, usable_h / 60 )
	step_x := nice_step( f64( plot.grid_w ), approx_x_ticks )
	step_y := nice_step( f64( plot.grid_h ), approx_y_ticks )

	tick_len := 5 * ts
	tx: f64 = 0
	for tx <= f64( plot.grid_w ) + 0.5 {

		sx := x0 + int( ( tx / f64( plot.grid_w ) ) * f64( usable_w ) )
		if sx >= x0 && sx <= x1 {

			draw_vline( pixels, plot.width, plot.height, sx, y1, y1 + tick_len, plot.theme.axis )
			lbl := format_tick( tx, step_x ); defer delete( lbl )
			lw := text_width( lbl, ts )
			draw_text( pixels, plot.width, plot.height,
				sx - lw / 2, y1 + tick_len + 4 * ts, lbl, plot.theme.text, ts )
		}
		tx += step_x
	}
	ty: f64 = 0
	for ty <= f64( plot.grid_h ) + 0.5 {

		sy := y1 - int( ( ty / f64( plot.grid_h ) ) * f64( usable_h ) )
		if sy >= y0 && sy <= y1 {

			draw_hline( pixels, plot.width, plot.height, x0 - tick_len, x0, sy, plot.theme.axis )
			lbl := format_tick( ty, step_y ); defer delete( lbl )
			lw := text_width( lbl, ts )
			draw_text( pixels, plot.width, plot.height,
				x0 - tick_len - 4 * ts - lw, sy - text_height( ts ) / 2, lbl, plot.theme.text, ts )
		}
		ty += step_y
	}

	// Axis labels
	if plot.x_label != "" {

		lw := text_width( plot.x_label, ts )
		lx := x0 + ( ( x1 - x0 ) - lw ) / 2
		draw_text( pixels, plot.width, plot.height, lx, y1 + ( 24 + 14 * ts ), plot.x_label, plot.theme.text, ts )
	}
	if plot.y_label != "" {

		lh := text_width( plot.y_label, ts )
		draw_text_vertical( pixels, plot.width, plot.height,
			4 + 6 * ts, y0 + ( ( y1 - y0 ) + lh ) / 2, plot.y_label, plot.theme.text, ts )
	}

	// Colour scale bar to the right
	render_colorbar( plot, pixels, x0, y0, x1, y1 )
}

@(private)
render_colorbar :: proc ( plot           : ^Plot,
                          pixels         : ^[ ]Color,
                          x0, y0, x1, y1 : int ) {

	ts := plot.text_scale
	bar_w := 16 * ts
	bar_x0 := x1 + 20
	bar_x1 := bar_x0 + bar_w
	if bar_x1 + 60 * ts > plot.width do return // not enough room

	bar_y0 := y0
	bar_y1 := y1
	height := bar_y1 - bar_y0
	if height <= 0 do return

	for sy in 0..<height {

		t := 1.0 - f64( sy ) / f64( height - 1 )
		val := plot.min_z + t * ( plot.max_z - plot.min_z )
		c := get_elevation_color( val, plot.min_z, plot.max_z )
		for x in bar_x0 ..< bar_x1 {

			set_pixel( pixels, plot.width, plot.height, x, bar_y0 + sy, c )
		}
	}
	draw_rect_outline( pixels, plot.width, plot.height, bar_x0, bar_y0, bar_x1, bar_y1, plot.theme.axis )

	// Tick labels on the colorbar
	step_z   := nice_step( plot.max_z - plot.min_z, 5 )
	first_tz := math.ceil( plot.min_z / step_z ) * step_z
	tz := first_tz
	for tz <= plot.max_z + step_z * 1e-9 {

		t := ( tz - plot.min_z ) / ( plot.max_z - plot.min_z )
		sy := bar_y1 - int( t * f64( height - 1 ) )
		draw_hline( pixels, plot.width, plot.height, bar_x1, bar_x1 + 4 * ts, sy, plot.theme.axis )
		lbl := format_tick( tz, step_z ); defer delete( lbl )
		draw_text( pixels, plot.width, plot.height,
			bar_x1 + 4 + 4 * ts, sy - text_height( ts ) / 2, lbl, plot.theme.text, ts )
		tz += step_z
	}
}

// Silence "unused import" if dashed helpers aren't used in some builds.
@(private)
_unused := proc() { _ = fmt.tprint(""); _ = draw_dashed_hline; _ = draw_dashed_vline }

@(private)
render_histogram :: proc ( plot           : ^Plot,
                           pixels         : ^[ ]Color,
                           x0, y0, x1, y1 : int ) {

	ts := plot.text_scale
	n_bins := len( plot.hist_counts )
	if n_bins == 0 do return

	// Ranges: X = bin edges, Y = 0..max_count ( with small headroom ).
	min_x := plot.hist_bin_edges[ 0 ]
	max_x := plot.hist_bin_edges[ n_bins ]
	max_c := 0
	for c in plot.hist_counts do if c > max_c do max_c = c
	min_y: f64 = 0
	max_y: f64 = f64( max_c ) * 1.10
	if max_y == 0 do max_y = 1

	// Ticks
	approx_x_ticks := max( 2, ( x1 - x0 ) / 100 )
	approx_y_ticks := max( 2, ( y1 - y0 ) / 60 )
	step_x := nice_step( max_x - min_x, approx_x_ticks )
	step_y := nice_step( max_y - min_y, approx_y_ticks )
	first_tx := math.ceil( min_x / step_x ) * step_x
	first_ty := math.ceil( min_y / step_y ) * step_y

	// Grid
	if plot.show_grid {

		tx := first_tx
		for tx <= max_x + step_x * 1e-9 {

			sx, _ := world_to_screen( plot, tx, 0, min_x, max_x, min_y, max_y )
			if sx > x0 && sx < x1 {

				draw_vline( pixels, plot.width, plot.height, sx, y0, y1, plot.theme.grid )
			}
			tx += step_x
		}
		ty := first_ty
		for ty <= max_y + step_y * 1e-9 {

			_, sy := world_to_screen( plot, 0, ty, min_x, max_x, min_y, max_y )
			if sy > y0 && sy < y1 {

				draw_hline( pixels, plot.width, plot.height, x0, x1, sy, plot.theme.grid )
			}
			ty += step_y
		}
	}

	// Frame
	draw_rect_outline( pixels, plot.width, plot.height, x0, y0, x1, y1, plot.theme.axis )

	// Bars
	// Make a slightly darker outline colour from hist_color.
	border := Color{
		u8( int( plot.hist_color[ 0 ] ) * 7 / 10 ),
		u8( int( plot.hist_color[ 1 ] ) * 7 / 10 ),
		u8( int( plot.hist_color[ 2 ] ) * 7 / 10 ),
		255,
	}
	for i in 0 ..< n_bins {

		left  := plot.hist_bin_edges[ i ]
		right := plot.hist_bin_edges[ i + 1 ]
		top   := f64(plot.hist_counts[ i ] )

		bx0, by_top := world_to_screen( plot, left,  top, min_x, max_x, min_y, max_y )
		bx1, by_bot := world_to_screen( plot, right, 0,   min_x, max_x, min_y, max_y )

		if bx1 - bx0 > 2 { bx0 += 1; bx1 -= 1 } // small gap between bars
		if by_top >= by_bot do continue
		draw_rect_fill   ( pixels, plot.width, plot.height, bx0, by_top, bx1, by_bot, plot.hist_color )
		draw_rect_outline( pixels, plot.width, plot.height, bx0, by_top, bx1, by_bot, border )
	}

	// Tick marks & labels
	tick_len := 5 * ts
	{
		tx := first_tx
		for tx <= max_x + step_x * 1e-9 {

			sx, _ := world_to_screen( plot, tx, 0, min_x, max_x, min_y, max_y )
			if sx >= x0 && sx <= x1 {

				draw_vline( pixels, plot.width, plot.height, sx, y1, y1 + tick_len, plot.theme.axis )
				lbl := format_tick( tx, step_x ); defer delete( lbl )
				lw := text_width( lbl, ts )
				draw_text( pixels, plot.width, plot.height,
					sx - lw / 2, y1 + tick_len + 4 * ts, lbl, plot.theme.text, ts )
			}
			tx += step_x
		}
	}
	{
		ty := first_ty
		for ty <= max_y + step_y * 1e-9 {

			_, sy := world_to_screen( plot, 0, ty, min_x, max_x, min_y, max_y )
			if sy >= y0 && sy <= y1 {

				draw_hline( pixels, plot.width, plot.height, x0 - tick_len, x0, sy, plot.theme.axis )
				lbl := format_tick( ty, step_y ); defer delete( lbl )
				lw := text_width( lbl, ts )
				draw_text( pixels, plot.width, plot.height,
					x0 - tick_len - 4 * ts - lw, sy - text_height( ts ) / 2, lbl, plot.theme.text, ts )
			}
			ty += step_y
		}
	}

	// Axis labels
	if plot.x_label != "" {

		lw := text_width( plot.x_label, ts )
		lx := x0 + ( ( x1 - x0 ) - lw ) / 2
		draw_text( pixels, plot.width, plot.height, lx, y1 + ( 24 + 14 * ts ), plot.x_label, plot.theme.text, ts )
	}
	if plot.y_label != "" {

		lh := text_width( plot.y_label, ts )
		draw_text_vertical( pixels, plot.width, plot.height,
			4 + 6 * ts, y0 + ( ( y1 - y0 ) + lh ) / 2, plot.y_label, plot.theme.text, ts )
	}

	// Legend ( single entry )
	if plot.show_legend && plot.hist_name != "" {

		pad := 6 * ts
		swatch_w := 18 * ts
		label_w := text_width( plot.hist_name, ts )
		box_w := pad * 2 + swatch_w + 6 + label_w
		box_h := pad * 2 + text_height( ts ) + 4

		lx0 := x1 + 12
		ly0 := y0
		if lx0 + box_w > plot.width - 4 {

			lx0 = x1 - box_w - 6
			ly0 = y0 + 6
		}
		lx1 := lx0 + box_w
		ly1 := ly0 + box_h
		draw_rect_fill   ( pixels, plot.width, plot.height, lx0, ly0, lx1, ly1, plot.theme.background )
		draw_rect_outline( pixels, plot.width, plot.height, lx0, ly0, lx1, ly1, plot.theme.axis )
		draw_rect_fill   ( pixels, plot.width, plot.height,
			lx0 + pad, ly0 + pad, lx0 + pad + swatch_w, ly0 + pad + text_height( ts ),
			plot.hist_color )
		draw_text( pixels, plot.width, plot.height,
			lx0 + pad + swatch_w + 6, ly0 + pad, plot.hist_name, plot.theme.text, ts )
	}

	// N and bin info just ABOVE the frame, centred ( inside top margin ).
	{
		total := 0
		for c in plot.hist_counts do total += c
		info := fmt.tprintf( "N=%d, bins=%d", total, n_bins )
		iw := text_width( info, ts )
		iy := y0 - text_height( ts ) - 2
		if iy < 2 do iy = 2
		draw_text( pixels, plot.width, plot.height,
			x0 + ( ( x1 - x0 ) - iw ) / 2, iy, info, plot.theme.text, ts )
	}
}
