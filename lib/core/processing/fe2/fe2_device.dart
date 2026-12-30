/// Film Engine 2's passes. Each is one fragment shader (`shaders/fe2/NAME.frag`)
/// and one Dart function (Fe2CpuDevice); both read the same uniforms, in
/// the same order, starting with the output size.
enum Fe2Kernel {
  prep(3, 1),
  down(5, 1),
  blur(81, 1),
  undo(8, 3),
  light(40, 2),
  glow(8, 2),
  soft(6, 2),
  lens(5, 1),
  lens2(11, 2),
  spill(5, 1),
  halation(14, 4),
  sharp(3, 4),
  expose(27, 1),
  noise(6, 1),
  develop(40, 4),
  view(35, 2),
  scan(17, 3),

  /// Tests only: a pass's colour or alpha, opaque.
  peek(3, 1);

  const Fe2Kernel(this.floats, this.samplers);

  /// Uniform floats, the output size (2) included.
  final int floats;
  final int samplers;

  String get asset => 'shaders/fe2/$name.frag';
}

/// An image on a device: 4 float channels per pixel (the 8-bit source and
/// the final picture aside).
abstract class Fe2Image {
  int get width;
  int get height;
}

/// Where the passes run: the GPU (Fe2GpuDevice) or the CPU (Fe2CpuDevice).
abstract class Fe2Device {
  /// The noise tile (Fe2Noise).
  Fe2Image get tile;

  /// One pass: [inputs] bound in order, [uniforms] after the output size.
  Fe2Image run(Fe2Kernel kernel, List<Fe2Image> inputs, List<double> uniforms, int width, int height);

  /// The image is no longer needed.
  void free(Fe2Image image);
}
