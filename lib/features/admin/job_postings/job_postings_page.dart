import 'package:flutter/material.dart';

import 'managed_job_table.dart';
import '../widgets/paginated_records.dart';
import 'job_posting.dart';
import 'job_posting_service.dart';

class JobPostingsPage extends StatefulWidget {
  const JobPostingsPage({
    super.key,
    required this.service,
    required this.query,
  });
  final JobPostingService service;
  final String query;

  @override
  State<JobPostingsPage> createState() => _JobPostingsPageState();
}

class _JobPostingsPageState extends State<JobPostingsPage> {
  String filter = 'All';

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final query = widget.query;
    if (service.loading) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (service.errorMessage != null) {
      return Column(
        children: [
          Text(service.errorMessage!, textAlign: TextAlign.center),
          TextButton(onPressed: service.reload, child: const Text('Retry')),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (service.fromCache)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Showing cached data while connecting to Firestore. Results may be incomplete.',
              style: TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final label in [
              'All',
              'Available',
              'Filled',
              'Expired',
              'Deleted',
            ])
              ChoiceChip(
                label: Text(label),
                selected: filter == label,
                onSelected: (_) => setState(() => filter = label),
              ),
          ],
        ),
        const SizedBox(height: 12),
        PaginatedRecords<JobPosting>(
          key: ValueKey(filter),
          records: service.jobs
              .where(
                (job) => filter == 'All' || job.status == filter.toLowerCase(),
              )
              .toList(),
          query: query,
          emptyMessage: service.jobs.isEmpty
              ? 'No job postings available.'
              : 'No matching records.',
          matches: (job, query) => job.search.contains(query.toLowerCase()),
          tableBuilder: (accounts) => ManagedJobTable(jobs: accounts),
        ),
      ],
    );
  }
}
