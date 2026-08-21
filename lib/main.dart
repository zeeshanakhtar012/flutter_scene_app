import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;


void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Scene Showcase',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.deepPurple, useMaterial3: true),
      home: const OrbitShowcase(),
    );
  }
}

class OrbitShowcase extends StatefulWidget {
  const OrbitShowcase({super.key});

  @override
  State<OrbitShowcase> createState() => _OrbitShowcaseState();
}

// One orbiting shape's config + live node reference.
class _OrbitItem {
  _OrbitItem({
    required this.node,
    required this.material,
    required this.baseColor,
    required this.label,
    required this.baseAngle,
    required this.radius,
    required this.orbitSpeed,
    required this.spinSpeed,
    required this.bobPhase,
  });

  final Node node;
  final PhysicallyBasedMaterial material;
  final vm.Vector4 baseColor;
  final String label;
  final double baseAngle;
  final double radius;
  final double orbitSpeed;
  final double spinSpeed;
  final double bobPhase;

  // 0..1 tap "pop" envelope, decayed each frame.
  double pulse = 0;
}

class _OrbitShowcaseState extends State<OrbitShowcase>
    with SingleTickerProviderStateMixin {
  final Scene scene = Scene();
  bool ready = false;

  late final Ticker _ticker;
  double _elapsed = 0;
  double _lastElapsed = 0;

  final List<_OrbitItem> _orbitItems = [];
  Node? _coreNode;
  PhysicallyBasedMaterial? _coreMaterial;
  double _corePulse = 0;

  // Latest camera/size the scene was rendered with, used to build pick rays.
  Camera? _activeCamera;
  Size _viewSize = Size.zero;

  String? _lastTappedLabel;
  int _tapCount = 0;

  // A vivid, distinct color per orbiting shape (linear RGBA 0..1).
  static final List<vm.Vector4> _palette = [
    vm.Vector4(0.95, 0.20, 0.25, 1.0), // red
    vm.Vector4(0.98, 0.55, 0.10, 1.0), // orange
    vm.Vector4(0.95, 0.85, 0.15, 1.0), // yellow
    vm.Vector4(0.25, 0.85, 0.35, 1.0), // green
    vm.Vector4(0.15, 0.75, 0.85, 1.0), // cyan
    vm.Vector4(0.20, 0.45, 0.95, 1.0), // blue
    vm.Vector4(0.60, 0.25, 0.90, 1.0), // purple
    vm.Vector4(0.95, 0.30, 0.65, 1.0), // pink
  ];

  @override
  void initState() {
    super.initState();

    Scene.initializeStaticResources().then((_) {
      // Glowing metallic core.
      final coreMaterial = PhysicallyBasedMaterial()
        ..baseColorFactor = vm.Vector4(1.0, 0.82, 0.35, 1.0)
        ..metallicFactor = 1.0
        ..roughnessFactor = 0.12
        ..emissiveFactor = vm.Vector4(0.55, 0.35, 0.05, 0.0);
      final coreNode = Node(
        mesh: Mesh(
          SphereGeometry(radius: 0.7, segments: 48, rings: 24),
          coreMaterial,
        ),
      );
      scene.add(coreNode);
      _coreNode = coreNode;
      _coreMaterial = coreMaterial;

      // Eight orbiting shapes, alternating cubes and spheres.
      final rand = math.Random(7);
      for (var i = 0; i < 8; i++) {
        final color = _palette[i % _palette.length];
        final isCube = i.isEven;

        final geometry = isCube
            ? CuboidGeometry(vm.Vector3(0.55, 0.55, 0.55))
            : SphereGeometry(radius: 0.32, segments: 32, rings: 16);

        final material = PhysicallyBasedMaterial()
          ..baseColorFactor = color
          ..metallicFactor = isCube ? 0.1 : 0.85
          ..roughnessFactor = isCube ? 0.55 : 0.25;

        final node = Node(mesh: Mesh(geometry, material));
        scene.add(node);

        _orbitItems.add(
          _OrbitItem(
            node: node,
            material: material,
            baseColor: color,
            label: isCube ? 'Cube ${i ~/ 2 + 1}' : 'Sphere ${i ~/ 2 + 1}',
            baseAngle: (2 * math.pi / 8) * i,
            radius: isCube ? 2.6 : 2.0,
            orbitSpeed: 0.35 + rand.nextDouble() * 0.15,
            spinSpeed: 0.8 + rand.nextDouble() * 1.2,
            bobPhase: rand.nextDouble() * math.pi * 2,
          ),
        );
      }

      if (mounted) setState(() => ready = true);
    });

    _ticker = createTicker((elapsed) {
      _elapsed = elapsed.inMilliseconds / 1000.0;
      final dt = math.max(0.0, _elapsed - _lastElapsed);
      _lastElapsed = _elapsed;

      // Spin the core slowly.
      _coreNode?.rotation = vm.Quaternion.axisAngle(
        vm.Vector3(0, 1, 0),
        _elapsed * 0.3,
      );

      // Decay the core's tap pulse and feed it back as scale + glow.
      if (_corePulse > 0) {
        _corePulse = math.max(0.0, _corePulse - dt * 2.0);
        final s = 1.0 + 0.35 * _easeOutBack(_corePulse);
        _coreNode?.scale = vm.Vector3(s, s, s);
        _coreMaterial?.emissiveFactor =
            vm.Vector4(0.55, 0.35, 0.05, 0.0) +
            vm.Vector4(2.5, 1.6, 0.3, 0.0) * _corePulse;
      }

      // Animate every orbiting shape: revolve around the core, bob up and
      // down, and spin on its own axis.
      for (final item in _orbitItems) {
        final angle = item.baseAngle + _elapsed * item.orbitSpeed;
        final y = math.sin(_elapsed * 1.2 + item.bobPhase) * 0.35;
        item.node.position = vm.Vector3(
          item.radius * math.cos(angle),
          y,
          item.radius * math.sin(angle),
        );
        item.node.rotation = vm.Quaternion.axisAngle(
          vm.Vector3(0.4, 1, 0.2).normalized(),
          _elapsed * item.spinSpeed,
        );

        // Tap feedback: pop scale + emissive flash.
        if (item.pulse > 0) {
          item.pulse = math.max(0.0, item.pulse - dt * 2.0);
          final s = 1.0 + 0.6 * _easeOutBack(item.pulse);
          item.node.scale = vm.Vector3(s, s, s);
          item.material.emissiveFactor =
              item.baseColor * (2.5 * item.pulse);
        }
      }

      if (mounted) setState(() {});
    });
    _ticker.start();
  }

  // Snappy decaying overshoot for tap pops.
  static double _easeOutBack(double t) {
    final c = 1.70158 * 1.2;
    return 1 + (c + 1) * math.pow(t - 1, 3) + c * math.pow(t - 1, 2);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Camera _buildCamera(Duration elapsed) {
    final t = elapsed.inMilliseconds / 1000.0;
    const camRadius = 7.0;
    final angle = t * 0.12; // slow, cinematic drift
    final height = 2.2 + math.sin(t * 0.25) * 0.4;
    final camera = PerspectiveCamera(
      position: vm.Vector3(
        camRadius * math.cos(angle),
        height,
        camRadius * math.sin(angle),
      ),
      target: vm.Vector3.zero(),
    );
    _activeCamera = camera; // kept for screen->world pick rays
    return camera;
  }

  // Maps a tap to a world ray and pops whatever shape it hits.
  void _handleTapUp(TapUpDetails details) {
    final camera = _activeCamera;
    if (camera == null || _viewSize.isEmpty) return;

    final ray = camera.screenPointToRay(details.localPosition, _viewSize);
    final hit = scene.raycast(ray);
    if (hit == null) return;

    setState(() {
      _tapCount++;
    });

    if (identical(hit.node, _coreNode)) {
      _corePulse = 1.0;
      _lastTappedLabel = 'Core';
      return;
    }
    for (final item in _orbitItems) {
      if (identical(item.node, hit.node)) {
        item.pulse = 1.0;
        _lastTappedLabel = item.label;
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0B14),
      body: Stack(
        children: [
          Positioned.fill(
            child: !ready
                ? const Center(
              child: CircularProgressIndicator(color: Colors.white70),
            )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      _viewSize = constraints.biggest;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: _handleTapUp,
                        child: SceneView(scene, cameraBuilder: _buildCamera),
                      );
                    },
                  ),
          ),

          // Title overlay.
          Positioned(
            left: 24,
            right: 24,
            top: 56,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Flutter Scene',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Real-time 3D, built entirely in Dart 🚀',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: const [
                    _Badge('PBR materials'),
                    _Badge('Physics'),
                    _Badge('Runs on 6 platforms'),
                    _Badge('Flutter GPU + Impeller'),
                  ],
                ),
              ],
            ),
          ),

          // Tap feedback readout.
          if (_lastTappedLabel != null)
            Positioned(
              left: 20,
              bottom: 20,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                child: Text(
                  'Tapped $_lastTappedLabel  ·  $_tapCount ${_tapCount == 1 ? 'tap' : 'taps'}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),

          // Bottom-right credit watermark.
          Positioned(
            right: 20,
            bottom: 20,
            child: Text(
              'built with flutter_scene',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.45),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
