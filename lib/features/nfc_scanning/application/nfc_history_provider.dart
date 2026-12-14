import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/nfc_history_repository.dart';

final nfcHistoryRepositoryProvider = Provider<NfcHistoryRepository>(
  (ref) => NfcHistoryRepository(),
);
