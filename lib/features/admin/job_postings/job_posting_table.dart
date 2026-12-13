import 'package:flutter/material.dart';

import '../widgets/admin_table.dart';
import '../widgets/account_action.dart';
import 'job_posting.dart';

class JobPostingTable extends StatelessWidget {
  const JobPostingTable({
    super.key,
    required this.jobs,
    this.onChangeStatus,
    this.canChangeStatus,
    this.statusOf,
  });
  final List<JobPosting> jobs;
  final ValueChanged<JobPosting>? onChangeStatus;
  final bool Function(JobPosting)? canChangeStatus;
  final String Function(JobPosting)? statusOf;
  @override
  Widget build(BuildContext context) => AdminTable(
    headers: [
      'Job ID',
      'Practice name',
      'Role',
      'Status',
      'Expiry (MYT)',
      'Location',
      'Date',
      'Time',
      'Rate',
      'Contact',
      'Action',
    ],
    rows: jobs
        .map(
          (j) => DataRow(
            cells: [
              DataCell(Text(j.id)),
              DataCell(Text(j.practice)),
              DataCell(Text(j.role)),
              DataCell(_badge(statusOf?.call(j) ?? j.status)),
              DataCell(Text(j.expiry)),
              DataCell(Text(j.location)),
              DataCell(Text(j.date)),
              DataCell(Text(j.timeRange)),
              DataCell(Text(j.rate)),
              DataCell(Text(j.contactNumber)),
              DataCell(_jobAction(j)),
            ],
          ),
        )
        .toList(),
  );

  Widget _badge(String status) {
    final (ink, fill) = switch (status) {
      'available' => (0xFF166534, 0xFFDCFCE7),
      'filled' => (0xFF1E40AF, 0xFFDBEAFE),
      'expired' => (0xFF9A4008, 0xFFFFEDD5),
      'deleted' => (0xFF991B1B, 0xFFFEE2E2),
      _ => (0xFF475569, 0xFFF1F5F9),
    };
    return Container(
      decoration: BoxDecoration(
        color: Color(fill),
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Text(
        status.isEmpty
            ? 'Unknown'
            : status[0].toUpperCase() + status.substring(1),
        style: TextStyle(
          color: Color(ink),
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
  }

  Widget _jobAction(JobPosting job) {
    final deleted = (statusOf?.call(job) ?? job.status) == 'deleted';
    final label = deleted ? 'Undo Delete' : 'Delete';
    return accountAction(
      label,
      deleted ? Colors.orange : Colors.red,
      onChangeStatus != null && canChangeStatus?.call(job) == true
          ? () => onChangeStatus!(job)
          : null,
    );
  }
}
