import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/trip_calculator.dart';

void main() {
  test('one way, round trip, and total trip charges', () {
    final one = estimateTripCost(
      distance: 200,
      mileage: 20,
      pricePerFuelMinor: 10000,
      unit: TripMileageUnit.kmPerLitre,
    );
    expect(one.distance, 200);
    expect(one.fuel, 10);
    expect(one.fuelCostMinor, 100000);
    expect(one.costPerDistanceMinor, 500);
    final round = estimateTripCost(
      distance: 200,
      mileage: 20,
      pricePerFuelMinor: 10000,
      unit: TripMileageUnit.kmPerLitre,
      roundTrip: true,
      extraCostMinor: 20000,
    );
    expect(round.distance, 400);
    expect(round.fuel, 20);
    expect(round.extraCostMinor, 20000);
    expect(round.totalCostMinor, 220000);
    expect(round.costPerDistanceMinor, 550);
  });

  test('US MPG and L/100km use coherent distance and fuel units', () {
    final metric = estimateTripCost(
      distance: 240,
      mileage: 8,
      pricePerFuelMinor: 10000,
      unit: TripMileageUnit.litresPer100Km,
    );
    expect(metric.fuel, closeTo(19.2, 1e-9));
    expect(metric.totalCostMinor, 192000);
    final us = estimateTripCost(
      distance: 240,
      mileage: 32,
      pricePerFuelMinor: 359.9,
      unit: TripMileageUnit.milesPerUsGallon,
    );
    expect(us.fuel, closeTo(7.5, 1e-9));
    expect(us.totalCostMinor, 2699);
  });

  test('unit conversion retains equivalent fuel and total trip costs', () {
    final original = estimateTripCost(
      distance: 123,
      mileage: 15.5,
      pricePerFuelMinor: 10037,
      unit: TripMileageUnit.kmPerLitre,
    );
    for (final unit in TripMileageUnit.values) {
      final converted = estimateTripCost(
        distance: unit.distanceFromKm(123),
        mileage: unit.mileageFromKmPerLitre(15.5),
        pricePerFuelMinor: unit.priceFromLitre(10037),
        unit: unit,
      );
      expect(converted.fuel, closeTo(unit.fuelFromLitres(original.fuel), 1e-9));
      expect(converted.totalCostMinor, original.totalCostMinor);
    }
  });

  test('zero fuel price and fractional price round only actual expense', () {
    final free = estimateTripCost(
      distance: 100,
      mileage: 20,
      pricePerFuelMinor: 0,
      unit: TripMileageUnit.kmPerLitre,
      extraCostMinor: 500,
    );
    expect(free.totalCostMinor, 500);
    expect(free.fuelCostMinor, 0);
    final fractional = estimateTripCost(
      distance: 40,
      mileage: 20,
      pricePerFuelMinor: 359.9,
      unit: TripMileageUnit.kmPerLitre,
    );
    expect(fractional.fuelCostMinor, 720);
  });

  test('rejects invalid or unrepresentable costs', () {
    TripCostEstimate cost({
      double distance = 10,
      double mileage = 10,
      double price = 100,
      int extra = 0,
    }) => estimateTripCost(
      distance: distance,
      mileage: mileage,
      pricePerFuelMinor: price,
      unit: TripMileageUnit.kmPerLitre,
      extraCostMinor: extra,
    );
    expect(() => cost(distance: 0), throwsArgumentError);
    expect(() => cost(mileage: 0), throwsArgumentError);
    expect(() => cost(price: -1), throwsArgumentError);
    expect(() => cost(extra: -1), throwsArgumentError);
    expect(() => cost(distance: double.infinity), throwsArgumentError);
    expect(() => cost(mileage: double.nan), throwsArgumentError);
    expect(() => cost(distance: 1e300), throwsArgumentError);
  });
}
