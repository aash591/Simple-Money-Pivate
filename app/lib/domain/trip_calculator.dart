/// Unit system for a fuel estimate. MPG here is miles per US gallon (not UK).
enum TripMileageUnit {
  kmPerLitre,
  litresPer100Km,
  milesPerUsGallon;

  bool get isUs => this == milesPerUsGallon;
  String get distanceLabel => isUs ? 'mi' : 'km';
  String get fuelLabel => isUs ? 'US gal' : 'L';
  String get mileageLabel => switch (this) {
    kmPerLitre => 'km/L',
    litresPer100Km => 'L/100 km',
    milesPerUsGallon => 'US MPG',
  };

  double distanceToKm(double distance) =>
      isUs ? distance * kmPerMile : distance;
  double distanceFromKm(double km) => isUs ? km / kmPerMile : km;
  double fuelFromLitres(double litres) =>
      isUs ? litres / litresPerUsGallon : litres;
  double pricePerLitre(double price) =>
      isUs ? price / litresPerUsGallon : price;
  double priceFromLitre(double price) =>
      isUs ? price * litresPerUsGallon : price;

  double mileageToKmPerLitre(double mileage) => switch (this) {
    kmPerLitre => mileage,
    litresPer100Km => 100 / mileage,
    milesPerUsGallon => mileage * kmPerMile / litresPerUsGallon,
  };
  double mileageFromKmPerLitre(double mileage) => switch (this) {
    kmPerLitre => mileage,
    litresPer100Km => 100 / mileage,
    milesPerUsGallon => mileage * litresPerUsGallon / kmPerMile,
  };
}

const kmPerMile = 1.609344;
const litresPerUsGallon = 3.785411784;

class TripCostEstimate {
  const TripCostEstimate({
    required this.distance,
    required this.fuel,
    required this.fuelCostMinor,
    required this.extraCostMinor,
    required this.totalCostMinor,
    required this.costPerDistanceMinor,
  });

  /// Distance and fuel in the chosen unit system, before display rounding.
  final double distance, fuel;
  final int fuelCostMinor, extraCostMinor, totalCostMinor, costPerDistanceMinor;
}

/// Price per litre or US gallon is supplied as (possibly fractional) minor
/// currency units. The price can have extra decimal precision, as petrol pump
/// prices often do. Round only the actual estimated fuel cost.
TripCostEstimate estimateTripCost({
  required double distance,
  required double mileage,
  required double pricePerFuelMinor,
  required TripMileageUnit unit,
  bool roundTrip = false,
  int extraCostMinor = 0,
}) {
  if (!distance.isFinite ||
      distance <= 0 ||
      !mileage.isFinite ||
      mileage <= 0 ||
      !pricePerFuelMinor.isFinite ||
      pricePerFuelMinor < 0 ||
      extraCostMinor < 0) {
    throw ArgumentError(
      'Enter a positive distance and mileage and nonnegative costs.',
    );
  }
  final totalDistance = distance * (roundTrip ? 2 : 1);
  final litres =
      unit.distanceToKm(totalDistance) / unit.mileageToKmPerLitre(mileage);
  final fuel = unit.fuelFromLitres(litres);
  final rawCost = fuel * pricePerFuelMinor;
  // Keep physically extreme input from producing unusable quantity displays.
  if (unit.distanceToKm(totalDistance) > 1e9 || litres > 1e9) {
    throw ArgumentError('The estimated trip size is too large.');
  }
  // Keep rounding and integer calculations exact within the JS safe range too.
  const maxSafeMinor = 9000000000000;
  if (!fuel.isFinite ||
      fuel <= 0 ||
      !rawCost.isFinite ||
      rawCost + extraCostMinor > maxSafeMinor) {
    throw ArgumentError('The estimated trip size or cost is too large.');
  }
  final fuelCost = rawCost.round();
  final total = fuelCost + extraCostMinor;
  final unitCost = (rawCost + extraCostMinor) / totalDistance;
  if (!unitCost.isFinite || unitCost > maxSafeMinor) {
    throw ArgumentError('The cost per distance is too large.');
  }
  return TripCostEstimate(
    distance: totalDistance,
    fuel: fuel,
    fuelCostMinor: fuelCost,
    extraCostMinor: extraCostMinor,
    totalCostMinor: total,
    costPerDistanceMinor: unitCost.round(),
  );
}
