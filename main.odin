package main

import "core:fmt"
import "core:math"
import "core:math/rand"
import plt "./plots_bare_minimum"

main :: proc( ) {

	fmt.printfln( "Begin test Plots Bare Minimum..." )

	generate_standard_plot( )
	generate_four_quadrants_plot( )
	generate_histogram_plot( )
	generate_elevation_plot( )

	fmt.printfln( "...end test Plots Bare Minimum." )
}

generate_standard_plot :: proc( ) {

	N :: 50_000

	// Use the library helper to build the X axis values.
	x_data := plt.linearspace( -25.0, 25.0, N )
	y_sin  := make( [ ]f64, N )
	y_dot  := make( [ ]f64, N )
	defer {
		delete( x_data )
		delete( y_sin )
		delete( y_dot ) }

	for v, i in x_data {

		y_sin[ i ] = math.sin( v ) * 10.0
		y_dot[ i ] = math.cos( v * 0.5 ) * 5.0 + math.sin( v * 10.0 )
	}

	plot, _ := plt.create_plot( 1920, 1080, .Light )
	defer plt.destroy_plot( & plot )

	plt.set_title( & plot, "Standard Plot - Trigonometric Traces" )
	plt.set_axis_labels( & plot, "time (s)", "amplitude" )

	green := plt.Color{  40, 200,  40, 255 }
	blue  := plt.Color{  40, 100, 220, 255 }

	plt.add_trace( & plot, "Sine Wave",      x_data, y_sin, green, .Line )
	plt.add_trace( & plot, "Scattered Wave", x_data, y_dot, blue,  .Dot  )

	plt.save_png( & plot, "plot_standard.png" )
	fmt.println( ">> plot_standard.png generated!" )
}

// Demonstrates "all four quadrants": data spans negative & positive on both axes,
// so the zero-axes are drawn through the origin like a math plot.
generate_four_quadrants_plot :: proc( ) {

	N :: 2_000

	x  := plt.linearspace( -10.0, 10.0, N )
	y1 := make( [ ]f64, N )
	y2 := make( [ ]f64, N )
	y3 := make( [ ]f64, N )
	defer { delete( x ); delete( y1 ); delete( y2 ); delete( y3 ) }

	for t, i in x {

		y1[ i ] = math.sin( t )           // [-1, 1]
		y2[ i ] = 0.1 * t                  // straight line through origin
		y3[ i ] = 0.05 * t * t - 2.0       // parabola dipping into negatives
	}

	plot, _ := plt.create_plot( 1280, 800, .Dark )
	defer plt.destroy_plot( & plot )

	plt.set_title( & plot, "Four-Quadrant Plot" )
	plt.set_axis_labels( & plot, "x", "f(x)" )
	plt.set_text_scale( & plot, 3 ) // triple-size ticks/legend/labels for 4K

	plt.add_trace_auto( & plot, "sin(x)",       x, y1, .Line )
	plt.add_trace_auto( & plot, "0.1 * x",      x, y2, .Line )
	plt.add_trace_auto( & plot, "0.05x^2 - 2",  x, y3, .Line )

	plt.save_png( & plot, "plot_four_quadrants.png" )
	fmt.println( ">> plot_four_quadrants.png generated!" )
}

// Histogram of normally-distributed samples (rand.norm_float64).
generate_histogram_plot :: proc( ) {

	N :: 100_000
	samples := make( [ ]f64, N )
	defer delete( samples )

	for i in 0 ..< N {

		samples[ i ] = rand.norm_float64( )
	}

	plot, _ := plt.create_plot( 1280, 800, .Light )
	defer plt.destroy_plot( & plot )

	plt.set_title( & plot, "Histogram - Standard Normal Distribution" )
	plt.set_axis_labels( & plot, "value", "frequency" )
	plt.set_text_scale( & plot, 2 ) // double-size text

	color := plt.Color{ 90, 140, 220, 255 }
	plt.add_histogram( & plot, "samples", samples, 60, color )

	plt.save_png( & plot, "plot_histogram.png" )
	fmt.println( ">> plot_histogram.png generated!" )
}

generate_elevation_plot :: proc( ) {

	grid_x :: 400
	grid_y :: 400
	z_data := make( [ ]f64, grid_x * grid_y )
	defer delete( z_data )

	for y in 0 ..< grid_y {

		for x in 0 ..< grid_x {

			nx := ( f64( x ) / f64( grid_x ) - 0.5 ) * 10.0
			ny := ( f64( y ) / f64( grid_y ) - 0.5 ) * 10.0
			distance := math.sqrt( nx * nx + ny * ny )
			z := math.sin( distance * 3.0 ) / ( distance + 1.0 )
			z_data[ y * grid_x + x ] = z
		}
	}

	plot, _ := plt.create_plot( 1100, 1000, .Dark )
	defer plt.destroy_plot( & plot )

	plt.set_text_scale( & plot, 2 ) // single-size ticks/legend/labels

	plt.set_title( & plot, "Elevation / Heatmap" )
	plt.set_axis_labels( & plot, "grid x", "grid y" )

	plt.add_elevation( & plot, z_data, grid_x, grid_y )

	plt.save_jpg( & plot, "plot_elevation.jpg", 100 )
	fmt.println( ">> plot_elevation.jpg generated!" )
}
