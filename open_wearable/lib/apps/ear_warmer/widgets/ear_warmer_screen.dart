import 'package:material_ui/material_ui.dart';

class EarWarmersScreen extends StatelessWidget {
  const EarWarmersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ear Warmers 🔥')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              'Ziel-Temperatur',
              style: TextStyle(fontSize: 20),
            ),
            const SizedBox(height: 12),
            Text(
              '37.0 °C',
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            const SizedBox(height: 24),
            Slider(
              value: 37.0,
              min: 30,
              max: 40,
              divisions: 20,
              onChanged: (value) {
                // später: Ziel-Temp an Regler übergeben
              },
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () {
                // später: Regler starten (LED/Speaker/CPU-Last)
              },
              icon: const Icon(Icons.local_fire_department),
              label: const Text('Wärmen starten'),
            ),
          ],
        ),
      ),
    );
  }
}
