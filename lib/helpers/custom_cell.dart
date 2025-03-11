import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../dialogs/show_truck.dart';

class CustomCellWidget extends StatefulWidget {
  final String data;
  final String columnName;
  final String rowId;
  final VoidCallback onEdit;

  const CustomCellWidget(
      {required this.data,
      required this.columnName,
      required this.rowId,
      required this.onEdit,
      super.key});

  @override
  _CustomCellWidgetState createState() => _CustomCellWidgetState();
}

class _CustomCellWidgetState extends State<CustomCellWidget> {
  bool _isHovered = false;
  bool _isClicked = false;
  bool? _isChecked;

  final List<String> _boolColumns = ['dok', 'sad', 'zc_299_291', 'czy_kg'];

  @override
  void initState() {
    super.initState();
    if (_boolColumns.contains(widget.columnName)) {
      setState(() {
        _isChecked = widget.data == '1';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    String displayData = '';

    try {
      DateTime date = DateTime.parse(widget.data);
      displayData = DateFormat('dd-MM-yyyy').format(date);
    } catch (e) {
      displayData = widget.data;
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: () {
          if (!_boolColumns.contains(widget.columnName)) {
            if (widget.columnName == 'id') {
              showDialog(
                  context: context, builder: (context) => ShowTruckDialog(truckId: widget.rowId));
            } else {
              Clipboard.setData(ClipboardData(text: displayData));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                    content: Text('Skopiowano: $displayData'),
                    duration: const Duration(seconds: 1)),
              );
            }
          }
        },
        onTapDown: (_) => setState(() => _isClicked = true),
        onTapUp: (_) => setState(() => _isClicked = false),
        child: Stack(
          children: [
            if (_boolColumns.contains(widget.columnName))
              Align(
                alignment: Alignment.center,
                //widthFactor: 2.4,
                child: Checkbox(
                  value: _isChecked,
                  onChanged: (bool? value) {
                    setState(() {
                      _isChecked = value;
                    });
                    widget.onEdit();
                  },
                ),
              )
            else
              Container(
                width: widget.columnName == 'uwagi' ? 400 : null,
                decoration: _isHovered
                    ? BoxDecoration(
                        color: _isClicked
                            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.2)
                            : (_isHovered
                                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1)
                                : null),
                        borderRadius: BorderRadius.circular(16),
                      )
                    : null,
                margin: const EdgeInsets.all(3),
                child: Align(
                  alignment: Alignment.center,
                  child: Text(
                    displayData,
                    textAlign: TextAlign.center,
                    //textScaler: TextScaler.linear(0.75),
                    softWrap: true,
                  ),
                ),
              ),
            if (_isHovered && !_boolColumns.contains(widget.columnName) && widget.columnName != 'id')
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  margin: const EdgeInsets.all(8),
                  height: 35,
                  width: 35,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    iconSize: 20,
                    icon: const Icon(Icons.edit),
                    onPressed: widget.onEdit,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
