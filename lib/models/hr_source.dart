enum HrSource {
  ble,
  antPlus,
}

extension HrSourceLabel on HrSource {
  String get label {
    switch (this) {
      case HrSource.ble:
        return 'BLE';
      case HrSource.antPlus:
        return 'ANT+';
    }
  }

  String get logValue {
    switch (this) {
      case HrSource.ble:
        return 'ble';
      case HrSource.antPlus:
        return 'ant_plus';
    }
  }
}
