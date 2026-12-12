import 'package:flutter/material.dart';

import 'verification_detail_view.dart';
import 'verification_service.dart';
import 'verification_submission.dart';

class VerificationManagementPage extends StatefulWidget {
  const VerificationManagementPage({super.key, this.service});
  final VerificationService? service;

  @override
  State<VerificationManagementPage> createState() =>
      _VerificationManagementPageState();
}

class _VerificationManagementPageState
    extends State<VerificationManagementPage> {
  late final VerificationService _service;
  final _searchController = TextEditingController();
  final List<VerificationSubmission> _items = [];
  List<VerificationSubmission> _history = [];
  String _query = '';
  String? _accountType;
  String? _queueCursor;
  String? _historyCursor;
  String? _error;
  String? _historyError;
  bool _loading = true;
  bool _loadingMore = false;
  bool _historyHasMore = false;
  String? _serverLatestId;
  bool _historyHasOmitted = false;
  int _historyOmittedCount = 0;
  bool _reviewing = false;
  int _detailRequest = 0;

  void _backToQueue() {
    setState(() {
      _detailRequest++;
      _selected = null;
      _loadingMore = false;
      _error = null;
    });
  }

  VerificationSubmission? _selected;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? VerificationService();
    _loadQueue();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadQueue({bool append = false}) async {
    if (_loadingMore || (_loading && append)) return;
    setState(() {
      _error = null;
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
        _queueCursor = null;
        _items.clear();
      }
    });
    try {
      final result = await _service.listPending(
        accountType: _accountType,
        pageToken: append ? _queueCursor : null,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(
          result.items.where(
            (item) => !_items.any(
              (existing) =>
                  existing.uid == item.uid &&
                  existing.submissionId == item.submissionId,
            ),
          ),
        );
        _queueCursor = result.nextPageToken;
        _loading = false;
        _loadingMore = false;
      });
    } on VerificationException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'The pending verification queue could not be loaded.';
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _openSubmission(VerificationSubmission queueItem) async {
    setState(() {
      _selected = queueItem;
      _history = [];
      _historyCursor = null;
      _historyHasMore = false;
      _historyHasOmitted = false;
      _historyOmittedCount = 0;
      _historyError = null;
      _loading = true;
      _error = null;
    });
    await _loadSubmission(queueItem, resetHistory: true);
  }

  Future<void> _loadSubmission(
    VerificationSubmission submission, {
    String? historyToken,
    bool resetHistory = false,
  }) async {
    final request = ++_detailRequest;
    setState(() {
      if (resetHistory) {
        _error = null;
        _historyError = null;
        _loadingMore = false;
        _serverLatestId = null;
        _history = [];
        _historyCursor = null;
        _historyHasMore = false;
        _historyHasOmitted = false;
        _historyOmittedCount = 0;
        _loading = true;
      } else {
        _loadingMore = true;
        _historyError = null;
      }
    });
    try {
      final (selected, historyPage) = await _service.getSubmission(
        uid: submission.uid,
        submissionId: submission.submissionId,
        historyPageToken: historyToken,
      );
      if (!mounted || request != _detailRequest) return;
      setState(() {
        _selected = selected;
        _serverLatestId = historyPage.latestSubmittedId;
        for (final item in historyPage.items) {
          if (!_history.any(
            (existing) => existing.submissionId == item.submissionId,
          )) {
            _history.add(item);
          }
        }
        _historyHasMore = historyPage.hasMore;
        _historyCursor = historyPage.nextPageToken;
        _historyHasOmitted =
            _historyHasOmitted || historyPage.hasOmittedRecords;
        _historyOmittedCount += historyPage.omittedCount;
        _historyError = null;
        _loading = false;
        _loadingMore = false;
      });
    } on VerificationException catch (error) {
      if (!mounted || request != _detailRequest) return;
      setState(() {
        if (resetHistory) _error = error.message;
        _historyError = error.message;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || request != _detailRequest) return;
      setState(() {
        _historyError = 'Submission details could not be loaded.';
        if (resetHistory) _error = _historyError;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _loadMoreHistory() async {
    final selected = _selected;
    final cursor = _historyCursor;
    if (_reviewing || selected == null || cursor == null || _loadingMore) {
      return;
    }
    await _loadSubmission(selected, historyToken: cursor);
  }

  Future<void> _selectRevision(VerificationSubmission revision) async {
    if (_reviewing || revision.submissionId == _selected?.submissionId) return;
    await _openSubmission(revision);
  }

  String? _pendingDecision;

  void _beginReview(String decision) {
    final selected = _selected;
    if (selected == null || !_isReviewEligible(selected)) return;
    setState(() {
      // Freeze the selection while confirming, even if history is in flight.
      _detailRequest++;
      _loadingMore = false;
      _pendingDecision = decision;
    });
  }

  Future<void> _submitReview(String? reason) async {
    final submission = _selected;
    final decision = _pendingDecision;
    if (submission == null ||
        decision == null ||
        !_isReviewEligible(submission))
      return;
    setState(() {
      _detailRequest++;
      _loadingMore = false;
      _pendingDecision = null;
      _reviewing = true;
    });
    try {
      await _service.review(
        uid: submission.uid,
        submissionId: submission.submissionId,
        decision: decision,
        rejectionReason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            decision == 'approved'
                ? 'Verification approved.'
                : 'Verification rejected.',
          ),
        ),
      );
      await _loadQueue();
      if (mounted) await _loadSubmission(submission, resetHistory: true);
    } on VerificationException catch (error) {
      if (!mounted) return;
      if (error.code == 'unauthenticated' || error.code == 'http-401') {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Administrator sign-in required'),
            content: const Text(
              'Your review was not saved. Sign out and sign in again, then retry the review.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
      // The backend is authoritative; refresh details after stale or duplicate
      // review errors so the screen reflects the current revision state.
      if (mounted) await _loadSubmission(submission, resetHistory: true);
    } catch (error, stackTrace) {
      debugPrint('VERIFICATION REVIEW ERROR: $error');
      debugPrint('VERIFICATION REVIEW STACK: $stackTrace');

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Review error: $error'),
          duration: const Duration(seconds: 8),
        ),
      );
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  bool _isReviewEligible(VerificationSubmission selected) {
    final latest = _latestSubmittedId;
    return selected.isPending &&
        latest != null &&
        selected.submissionId == latest &&
        !_reviewing;
  }

  String? get _latestSubmittedId {
    if (_serverLatestId != null) return _serverLatestId;
    // Older functions only provide history. Require a complete list in that case.
    if (_historyHasMore || _historyHasOmitted || _historyError != null) {
      return null;
    }
    final submitted = _history
        .where((item) => item.state == 'submitted')
        .toList();
    submitted.sort((a, b) {
      final dateOrder =
          (b.submittedAt ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
            a.submittedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
          );
      return dateOrder != 0
          ? dateOrder
          : b.submissionId.compareTo(a.submissionId);
    });
    return submitted.isEmpty ? null : submitted.first.submissionId;
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    if (selected != null) {
      // Unmount the browser PDF before showing any confirmation controls.
      if (_pendingDecision != null) {
        return ReviewConfirmation(
          submission: selected,
          approving: _pendingDecision == 'approved',
          onCancel: () => setState(() => _pendingDecision = null),
          onConfirm: _submitReview,
        );
      }
      if (_reviewing) {
        return const Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            children: [
              LinearProgressIndicator(),
              SizedBox(height: 12),
              Text('Saving review…'),
            ],
          ),
        );
      }
      if (_error != null) {
        return _errorPanel(
          _error!,
          () => _loadSubmission(selected, resetHistory: true),
        );
      }
      if (_loading && _history.isEmpty) {
        return const Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return VerificationDetailView(
        service: _service,
        submission: selected,
        history: _history,
        historyHasMore: _historyHasMore,
        historyHasOmittedRecords: _historyHasOmitted,
        historyError: _historyError,
        historyOmittedCount: _historyOmittedCount,
        latestSubmittedId: _latestSubmittedId,
        historyComplete: _latestSubmittedId != null,
        isLatestSubmitted: selected.submissionId == _latestSubmittedId,
        reviewing: _reviewing,
        onBack: _backToQueue,
        onLoadMoreHistory: _loadMoreHistory,
        onRetryHistory: _loadMoreHistory,
        onSelectRevision: _selectRevision,
        onApprove: () => _beginReview('approved'),
        onReject: () => _beginReview('rejected'),
      );
    }
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) return _errorPanel(_error!, _loadQueue);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 14,
          runSpacing: 10,
          children: [
            SizedBox(
              width: 320,
              child: TextField(
                controller: _searchController,
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
                decoration: InputDecoration(
                  labelText: 'Search applicant or email',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close),
                        ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Account type'),
                const SizedBox(width: 8),
                DropdownButton<String?>(
                  value: _accountType,
                  items: const [
                    DropdownMenuItem<String?>(value: null, child: Text('All')),
                    DropdownMenuItem<String?>(
                      value: 'locum',
                      child: Text('Locum'),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'practice_owner',
                      child: Text('Practice Owner'),
                    ),
                  ],
                  onChanged: _loadingMore
                      ? null
                      : (value) {
                          setState(() => _accountType = value);
                          _loadQueue();
                        },
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Refresh pending submissions',
                  onPressed: _loadingMore ? null : () => _loadQueue(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '${_filteredItems.length} loaded pending submission(s)',
          style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
        ),
        const SizedBox(height: 10),
        if (_items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: Text('No pending verification submissions.')),
          )
        else if (_filteredItems.isEmpty)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(
              child: Text('No loaded submissions match this search.'),
            ),
          )
        else
          _queueTable(_filteredItems),
        if (_queueCursor != null)
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              onPressed: _loadingMore ? null : () => _loadQueue(append: true),
              icon: _loadingMore
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.expand_more),
              label: Text(_loadingMore ? 'Loading' : 'Load more submissions'),
            ),
          ),
      ],
    );
  }

  List<VerificationSubmission> get _filteredItems => _items.where((item) {
    if (_accountType != null && item.accountType != _accountType) return false;
    if (_query.isEmpty) return true;
    return '${item.applicantName} ${item.email}'.toLowerCase().contains(_query);
  }).toList();

  Widget _queueTable(List<VerificationSubmission> items) => Card(
    margin: EdgeInsets.zero,
    color: Colors.white,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: Color(0xFFDCE6E9)),
      borderRadius: BorderRadius.circular(8),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: IntrinsicWidth(
            child: DataTable(
              headingRowHeight: 48,
              dataRowMinHeight: 56,
              dataRowMaxHeight: 64,
              horizontalMargin: 20,
              columnSpacing: 24,
              headingRowColor: const WidgetStatePropertyAll(Color(0xFFE7F1F4)),
              headingTextStyle: const TextStyle(
                color: Color(0xFF285D65),
                fontWeight: FontWeight.w600,
              ),
              border: const TableBorder(
                horizontalInside: BorderSide(color: Color(0xFFDCE6E9)),
              ),
              columns: const [
                DataColumn(
                  label: Text('Applicant'),
                  columnWidth: IntrinsicColumnWidth(flex: 2),
                ),
                DataColumn(
                  label: Text('Email'),
                  columnWidth: IntrinsicColumnWidth(flex: 3),
                ),
                DataColumn(
                  label: Text('Account type'),
                  columnWidth: IntrinsicColumnWidth(flex: 2),
                ),
                DataColumn(
                  label: Text('Submitted'),
                  columnWidth: IntrinsicColumnWidth(flex: 1),
                ),
                DataColumn(
                  label: Text('Status'),
                  columnWidth: IntrinsicColumnWidth(flex: 1),
                ),
                DataColumn(
                  label: Text('Action'),
                  headingRowAlignment: MainAxisAlignment.end,
                ),
              ],
              rows: items
                  .map(
                    (item) => DataRow(
                      cells: [
                        DataCell(Text(item.applicantName)),
                        DataCell(Text(item.email)),
                        DataCell(Text(item.accountTypeLabel)),
                        DataCell(Text(_formatDate(item.submittedAt))),
                        const DataCell(_PendingLabel()),
                        DataCell(
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF285D65),
                              ),
                              onPressed: _loadingMore
                                  ? null
                                  : () => _openSubmission(item),
                              child: const Text('View Details'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _errorPanel(String message, VoidCallback retry) => Padding(
    padding: const EdgeInsets.all(40),
    child: Column(
      children: [
        if (_selected != null)
          TextButton.icon(
            onPressed: _reviewing ? null : _backToQueue,
            icon: const Icon(Icons.arrow_back),
            label: const Text('Back to submissions'),
          ),
        const Icon(Icons.cloud_off_outlined, color: Colors.blueGrey, size: 34),
        const SizedBox(height: 8),
        Text(message, textAlign: TextAlign.center),
        TextButton.icon(
          onPressed: retry,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      ],
    ),
  );

  String _formatDate(DateTime? date) => date == null
      ? 'Date unavailable'
      : '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

class _PendingLabel extends StatelessWidget {
  const _PendingLabel();
  @override
  Widget build(BuildContext context) => const Chip(
    label: Text('Pending'),
    labelStyle: TextStyle(
      color: Color(0xFF8B6413),
      fontWeight: FontWeight.w600,
    ),
    backgroundColor: Color(0xFFFFF4D6),
    side: BorderSide.none,
  );
}
