import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/app_exception.dart';
import '../data/delivery_attempt_logic.dart';
import '../data/delivery_labels.dart';
import '../data/delivery_repository.dart';
import '../data/proof_photo.dart';
import '../providers/delivery_detail_providers.dart';
import '../widgets/proof_photo_field.dart';

/// Tells the store about a problem on the road (a torn bag, a refused delivery, a flat tyre). The lot and a photo are
/// optional; the type, a description and the quantity of a named lot are not. A refusal before the goods were handed over is reported here
/// as "Khách từ chối nhận", not as a return.
class IncidentReportScreen extends ConsumerStatefulWidget {
  const IncidentReportScreen({super.key, required this.deliveryId});

  final String deliveryId;

  @override
  ConsumerState<IncidentReportScreen> createState() => _IncidentReportScreenState();
}

class _IncidentReportScreenState extends ConsumerState<IncidentReportScreen> {
  final _description = TextEditingController();
  final _affected = TextEditingController();
  String? _type;
  String? _allocationId;
  PickedPhoto? _photo;
  String? _uploadedUrl;
  String? _uploadedPath;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _description.dispose();
    _affected.dispose();
    super.dispose();
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _takePhoto() async {
    try {
      final photo = await ref.read(proofPhotoServiceProvider).takePhoto();
      if (photo != null && mounted) setState(() => _photo = photo);
    } on PhotoException catch (error) {
      if (mounted) _say(error.message);
    }
  }

  IncidentDraft _draft(List<IncidentLot> lots) => IncidentDraft(
        lots: lots,
        incidentType: _type,
        description: _description.text,
        allocationId: _allocationId,
        affectedText: _affected.text,
      );

  Future<void> _submit(String? attemptId, List<IncidentLot> lots) async {
    final draft = _draft(lots);
    if (!draft.isValid) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    final controller = ref.read(deliveryDetailProvider(widget.deliveryId).notifier);
    try {
      String? evidenceUrl;
      final photo = _photo;
      if (photo != null) {
        if (_uploadedUrl == null || _uploadedPath != photo.path) {
          _uploadedUrl = await ref.read(deliveryRepositoryProvider).uploadProofPhoto(photo);
          _uploadedPath = photo.path;
        }
        evidenceUrl = _uploadedUrl;
      }
      await controller.reportIncident(draft.toRequest(attemptId: attemptId, evidenceImageUrl: evidenceUrl));
      if (!mounted) return;
      _say('Đã gửi báo cáo sự cố cho cửa hàng.');
      context.pop();
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final delivery = ref.watch(deliveryDetailProvider(widget.deliveryId)).valueOrNull?.delivery;
    final lines = delivery == null ? const <CarriedLine>[] : carriedLines(delivery);
    final lots = incidentLots(lines);
    final draft = _draft(lots);
    final selectedLot = draft.selectedLot;

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: const Text('Báo cáo sự cố')),
      body: delivery == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Báo ngay khi có sự cố trên đường. Khách từ chối nhận trước khi giao cũng báo ở đây.',
                  style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Loại sự cố *'),
                  items: [
                    for (final entry in failureReasonLabels.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _type = value),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _description,
                  onChanged: (_) => setState(() {}),
                  minLines: 3,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Mô tả chi tiết *', hintText: 'VD: Rách 1 bao trên đường'),
                ),
                if (lots.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String?>(
                    initialValue: _allocationId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Lô bị ảnh hưởng (nếu có)'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Không chọn')),
                      for (final lot in lots) DropdownMenuItem<String?>(value: lot.allocationId, child: Text(lot.label, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                              _allocationId = value;
                              if (value == null) _affected.clear();
                            }),
                  ),
                  if (selectedLot != null) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _affected,
                      onChanged: (_) => setState(() {}),
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Số lượng bị ảnh hưởng (đơn vị nhỏ nhất) *',
                        helperText: 'Tối đa ${selectedLot.max} của lô này.',
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 16),
                ProofPhotoField(
                  label: 'Ảnh hiện trường (nếu có)',
                  photo: _photo,
                  enabled: !_busy,
                  onTake: _takePhoto,
                  onRemove: () => setState(() {
                    _photo = null;
                    _uploadedUrl = null;
                  }),
                ),
                const SizedBox(height: 24),
              ],
            ),
      bottomNavigationBar: delivery == null
          ? null
          : Container(
              decoration: const BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.borderSubtle))),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // What went wrong sits next to the button, where the driver is looking.
                      if (_error != null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: AppColors.statusErrorSurface, borderRadius: BorderRadius.circular(8)),
                          child: Text(_error!, style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
                        )
                      else if (draft.problem != null && !_busy)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(draft.problem!, style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
                        ),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: draft.isValid && !_busy ? () => _submit(delivery.activeAttempt?.id, lots) : null,
                          icon: _busy
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.report_outlined),
                          label: const Text('Gửi báo cáo sự cố'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
