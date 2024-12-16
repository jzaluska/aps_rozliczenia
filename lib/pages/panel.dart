import 'package:flutter/material.dart';
import 'package:calendar_view/calendar_view.dart';

// Elevation
const double cardElevation = 5.0;

// BorderRadius
const BorderRadius cardBorderRadius = BorderRadius.all(Radius.circular(24.0));
const BorderRadius buttonBorderRadius = BorderRadius.all(Radius.circular(16.0));

// Font size
const double cardFontSizeTitle = 24.0;
const double cardFontSizeSubtitle = 16.0;

class PanelWidget extends StatefulWidget {
  const PanelWidget({super.key});

  @override
  State<PanelWidget> createState() => _PanelWidgetState();
}

class _PanelWidgetState extends State<PanelWidget> {
  final List<Map<String, String>> _trucks = [
    {'title': 'A-42 Costa', 'subtitle': 'Papryka'},
    {'title': 'A-43 Biber', 'subtitle': 'Murcot'},
    {'title': 'A-44 Biber', 'subtitle': 'Murcot'},
    {'title': 'A-45 Gelila', 'subtitle': 'Navel'},
    {'title': 'A-46 Biber', 'subtitle': 'Murcot'},
    {'title': 'A-47 Biber', 'subtitle': 'Murcot'},
    {'title': 'A-48 AKAN', 'subtitle': 'Euraka'},
    {'title': 'A-49 AKAN', 'subtitle': 'Euraka'},
    {'title': 'A-50 VODO', 'subtitle': 'Grejpfrut'},
    {'title': 'A-51 Hicham', 'subtitle': 'Pomidor G okrągły'},
    {'title': 'A-52 Hicham', 'subtitle': 'Pomidor G okrągły'},
    {'title': 'A-53 Unir', 'subtitle': '---'},
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        top: true,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            mainAxisSize: MainAxisSize.max,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ListView.builder(
                    //reverse: true,
                    clipBehavior: Clip.none,
                    scrollDirection: Axis.vertical,
                    itemCount: _trucks.length,
                    itemBuilder: (BuildContext context, int index) {
                      final itemData = _trucks[index];
                      return Column(
                        children: [
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16.0, vertical: 12.0),
                            tileColor:
                                Theme.of(context).colorScheme.primaryContainer,
                            leading: Icon(Icons.fire_truck,
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary), // Ikona po lewej stronie
                            trailing: const Icon(Icons.arrow_forward_ios,
                                color: Colors.blue),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                            title: Text(itemData['title']!),
                            subtitle: Text(itemData['subtitle']!),
                          ),
                          const SizedBox(height: 10),
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.max, children: [
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: Card(
                            clipBehavior: Clip.antiAliasWithSaveLayer,
                            color: Colors.blue,
                            elevation: cardElevation,
                            shape: const RoundedRectangleBorder(
                              borderRadius: cardBorderRadius,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Align(
                                  alignment: Alignment.topCenter,
                                  child: Text(
                                    'Auta w drodze',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyLarge
                                        ?.copyWith(
                                          fontSize: cardFontSizeSubtitle,
                                          fontWeight: FontWeight.w500,
                                        ),
                                  ),
                                ),
                                Text(
                                  '7',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyLarge
                                      ?.copyWith(
                                        fontSize: cardFontSizeTitle,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Card(
                            clipBehavior: Clip.antiAliasWithSaveLayer,
                            color: Colors.red,
                            elevation: cardElevation,
                            shape: const RoundedRectangleBorder(
                              borderRadius: cardBorderRadius,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Align(
                                  alignment: Alignment.topCenter,
                                  child: Text(
                                    'Brak dokumentów',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyLarge
                                        ?.copyWith(
                                          fontSize: cardFontSizeSubtitle,
                                          fontWeight: FontWeight.w500,
                                        ),
                                  ),
                                ),
                                Text(
                                  '2',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyLarge
                                      ?.copyWith(
                                        fontSize: cardFontSizeTitle,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: Card(
                            clipBehavior: Clip.antiAliasWithSaveLayer,
                            color: Colors.yellow,
                            elevation: cardElevation,
                            shape: const RoundedRectangleBorder(
                              borderRadius: cardBorderRadius,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Align(
                                  alignment: Alignment.topCenter,
                                  child: Text(
                                    'Brak fv transport',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyLarge
                                        ?.copyWith(
                                          fontSize: cardFontSizeSubtitle,
                                          fontWeight: FontWeight.w500,
                                        ),
                                  ),
                                ),
                                Text(
                                  '4',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyLarge
                                      ?.copyWith(
                                        fontSize: cardFontSizeTitle,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Card(
                            color: Colors.green,
                            elevation: cardElevation,
                            shape: const RoundedRectangleBorder(
                              borderRadius: cardBorderRadius,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Align(
                                  alignment: Alignment.topCenter,
                                  child: Text(
                                    'Gotowe, w drodze',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyLarge
                                        ?.copyWith(
                                          fontSize: cardFontSizeSubtitle,
                                          fontWeight: FontWeight.w500,
                                        ),
                                  ),
                                ),
                                Text(
                                  '3',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyLarge
                                      ?.copyWith(
                                        fontSize: cardFontSizeTitle,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Expanded(
                    flex: 4,
                    child: Card(
                      clipBehavior: Clip.antiAliasWithSaveLayer,
                      elevation: cardElevation,
                      shape: RoundedRectangleBorder(
                        borderRadius: cardBorderRadius,
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: MonthView(
                              cellAspectRatio: 1.49,
                              //useAvailableVerticalSpace: true, //Nie działało?
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
