import 'package:flutter/material.dart';
import '../services/connection_service.dart';

class LatencyBadge extends StatelessWidget {
  final ConnectionService connectionService;
  final bool compact;

  const LatencyBadge({
    super.key,
    required this.connectionService,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: connectionService,
      builder: (context, _) {
        final ping = connectionService.ping;
        final statusColor = ping < 15
            ? Colors.greenAccent
            : ping < 45
                ? Colors.orangeAccent
                : Colors.redAccent;

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 12,
            vertical: compact ? 4 : 6,
          ),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(compact ? 8 : 12),
            border: compact
                ? null
                : Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: compact ? 6 : 8,
                height: compact ? 6 : 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
              SizedBox(width: compact ? 6 : 8),
              Text(
                '$ping ms',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: compact ? 10 : 12,
                  fontFamily: 'monospace',
                  fontWeight: compact ? FontWeight.normal : FontWeight.bold,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
