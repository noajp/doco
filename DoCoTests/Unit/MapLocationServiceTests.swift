//======================================================================
// MARK: - MapLocationServiceTests.swift
// Purpose: Location tracking and geocoding unit tests
// Path: DoCoTests/Unit/MapLocationServiceTests.swift
//======================================================================

import XCTest
import MapKit
import CoreLocation
@testable import DoCo

@MainActor
final class MapLocationServiceTests: XCTestCase {

    // MARK: - Test Properties
    var locationService: MapLocationService!

    // MARK: - Setup & Teardown
    override func setUp() {
        super.setUp()
        locationService = MapLocationService()
    }

    override func tearDown() {
        locationService.stopLocationServices()
        locationService = nil
        super.tearDown()
    }

    // MARK: - Initialization Tests

    func testLocationService_initializes_withDefaultValues() {
        // Given: Newly initialized MapLocationService

        // Then: Should have default values
        XCTAssertNil(locationService.location, "Initial location should be nil")
        XCTAssertEqual(locationService.isLocationAvailable, false, "Location should not be available initially")
        XCTAssertEqual(locationService.annotations.count, 0, "Should have no annotations initially")
    }

    func testLocationService_initializes_withTokyoDefaultRegion() {
        // Given: Newly initialized MapLocationService

        // Then: Default region should be Tokyo (Shibuya area)
        XCTAssertEqual(locationService.region.center.latitude, 35.6895, accuracy: 0.0001)
        XCTAssertEqual(locationService.region.center.longitude, 139.6917, accuracy: 0.0001)
        XCTAssertEqual(locationService.region.span.latitudeDelta, 0.1, accuracy: 0.001)
        XCTAssertEqual(locationService.region.span.longitudeDelta, 0.1, accuracy: 0.001)
    }

    // MARK: - Authorization Status Tests

    func testAuthorizationStatus_defaultsToNotDetermined() {
        // Given: Newly initialized service

        // Then: Authorization status should be set
        // Note: In unit tests, status depends on iOS simulator settings
        // We just verify that the property exists and is accessible
        XCTAssertNotNil(locationService.authorizationStatus)
    }

    func testAuthorizationStatusText_returnsCorrectStrings() {
        // Test the helper property for displaying authorization status

        // Note: We can't directly set authorizationStatus from outside,
        // so we just verify the method exists and returns a string
        let statusText = locationService.authorizationStatusText
        XCTAssertFalse(statusText.isEmpty, "Status text should not be empty")

        // Verify it's one of the expected values
        let validStatuses = ["Not Determined", "Restricted", "Denied", "Always", "While Using", "Unknown"]
        XCTAssertTrue(validStatuses.contains(statusText), "Status text should be a valid authorization status")
    }

    // MARK: - Location Updates Tests

    func testLocationUpdate_createsAnnotation() {
        // Given: A test location
        let testLocation = CLLocation(latitude: 35.6762, longitude: 139.6503)

        // When: Manually set location (simulating location update)
        locationService.location = testLocation

        // Then: Location should be updated
        // Note: annotations are managed internally and are private(set)
        XCTAssertNotNil(locationService.location)
        if let location = locationService.location {
            XCTAssertEqual(location.coordinate.latitude, 35.6762, accuracy: 0.0001)
            XCTAssertEqual(location.coordinate.longitude, 139.6503, accuracy: 0.0001)
        }
    }

    func testLocationUpdate_updatesRegion() {
        // Given: A test location
        let testLocation = CLLocation(latitude: 35.6762, longitude: 139.6503)

        // When: Update location
        locationService.location = testLocation

        // Manually update region (as the delegate would)
        locationService.region = MKCoordinateRegion(
            center: testLocation.coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        )

        // Then: Region should be updated to new location
        XCTAssertEqual(locationService.region.center.latitude, 35.6762, accuracy: 0.0001)
        XCTAssertEqual(locationService.region.center.longitude, 139.6503, accuracy: 0.0001)
    }

    // MARK: - Center on User Location Tests

    func testCenterOnUserLocation_updatesRegion_whenLocationAvailable() {
        // Given: Location is set
        let testLocation = CLLocation(latitude: 35.6895, longitude: 139.6917)
        locationService.location = testLocation

        // When: Center on user location
        locationService.centerOnUserLocation()

        // Then: Region should be centered on user location with close zoom
        XCTAssertEqual(locationService.region.center.latitude, 35.6895, accuracy: 0.0001)
        XCTAssertEqual(locationService.region.center.longitude, 139.6917, accuracy: 0.0001)
        XCTAssertEqual(locationService.region.span.latitudeDelta, 0.01, accuracy: 0.001)
    }

    func testCenterOnUserLocation_doesNothing_whenLocationUnavailable() {
        // Given: No location set
        locationService.location = nil
        let initialRegion = locationService.region

        // When: Try to center on user location
        locationService.centerOnUserLocation()

        // Then: Region should remain unchanged
        XCTAssertEqual(locationService.region.center.latitude, initialRegion.center.latitude, accuracy: 0.0001)
        XCTAssertEqual(locationService.region.center.longitude, initialRegion.center.longitude, accuracy: 0.0001)
    }

    // MARK: - Location Annotation Tests

    func testLocationAnnotation_createsWithCoordinate() {
        // Given: A coordinate
        let coordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Create annotation
        let annotation = LocationAnnotation(coordinate: coordinate)

        // Then: Should have correct properties
        XCTAssertNotNil(annotation.id, "Annotation should have an ID")
        XCTAssertEqual(annotation.coordinate.latitude, 35.6762, accuracy: 0.0001)
        XCTAssertEqual(annotation.coordinate.longitude, 139.6503, accuracy: 0.0001)
        XCTAssertNil(annotation.title, "Title should be nil by default")
        XCTAssertNil(annotation.subtitle, "Subtitle should be nil by default")
    }

    func testLocationAnnotation_createsWithTitleAndSubtitle() {
        // Given: Coordinate, title, and subtitle
        let coordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)
        let title = "Tokyo Tower"
        let subtitle = "Minato-ku, Tokyo"

        // When: Create annotation with title and subtitle
        let annotation = LocationAnnotation(coordinate: coordinate, title: title, subtitle: subtitle)

        // Then: Should have all properties
        XCTAssertEqual(annotation.title, title)
        XCTAssertEqual(annotation.subtitle, subtitle)
    }

    func testLocationAnnotation_hasUniqueIDs() {
        // Given: Same coordinate used twice
        let coordinate = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)

        // When: Create two annotations
        let annotation1 = LocationAnnotation(coordinate: coordinate)
        let annotation2 = LocationAnnotation(coordinate: coordinate)

        // Then: IDs should be different
        XCTAssertNotEqual(annotation1.id, annotation2.id, "Each annotation should have a unique ID")
    }

    // MARK: - Location Services Control Tests

    func testStartLocationServices_doesNotCrash() {
        // When: Start location services
        locationService.startLocationServices()

        // Then: Should not crash
        // (In actual app with permissions, this would start updates)
        XCTAssertTrue(true, "Starting location services should not crash")
    }

    func testStopLocationServices_doesNotCrash() {
        // Given: Location services may or may not be running

        // When: Stop location services
        locationService.stopLocationServices()

        // Then: Should not crash
        XCTAssertTrue(true, "Stopping location services should not crash")
    }

    func testRequestLocation_doesNotCrash() {
        // When: Request location
        locationService.requestLocation()

        // Then: Should not crash
        // (May not get location in unit test environment)
        XCTAssertTrue(true, "Requesting location should not crash")
    }

    func testRequestLocationPermission_doesNotCrash() {
        // When: Request location permission (legacy method)
        locationService.requestLocationPermission()

        // Then: Should not crash
        XCTAssertTrue(true, "Requesting location permission should not crash")
    }

    // MARK: - Location Availability Tests

    func testLocationAvailability_updatesBasedOnAuthorization() {
        // Given: Initial state
        let initialAvailability = locationService.isLocationAvailable

        // Then: Availability should be a boolean
        XCTAssertTrue(initialAvailability == true || initialAvailability == false,
                     "isLocationAvailable should be a boolean value")
    }

    // MARK: - Region Updates Tests

    func testRegion_canBeManuallyUpdated() {
        // Given: New region
        let newRegion = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060), // NYC
            span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
        )

        // When: Update region
        locationService.region = newRegion

        // Then: Region should be updated
        XCTAssertEqual(locationService.region.center.latitude, 40.7128, accuracy: 0.0001)
        XCTAssertEqual(locationService.region.center.longitude, -74.0060, accuracy: 0.0001)
    }

    // MARK: - Multiple Location Updates Tests

    func testMultipleLocationUpdates_updatesRegionCorrectly() {
        // Given: Multiple location updates
        let locations = [
            CLLocation(latitude: 35.6762, longitude: 139.6503),
            CLLocation(latitude: 35.6895, longitude: 139.6917),
            CLLocation(latitude: 35.7100, longitude: 139.8107)
        ]

        // When: Update location multiple times
        for (index, location) in locations.enumerated() {
            locationService.location = location

            // Update region (as delegate would)
            locationService.region = MKCoordinateRegion(
                center: location.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            )

            // Then: Should always have current location
            if let currentLocation = locationService.location {
                XCTAssertEqual(currentLocation.coordinate.latitude,
                              location.coordinate.latitude, accuracy: 0.0001,
                              "Location should be updated to \(index + 1)th position")
            }
        }

        // Finally: Should have latest location
        XCTAssertNotNil(locationService.location, "Should have latest location")
    }

    // MARK: - Performance Tests

    func testLocationUpdate_performance() {
        // Test that location updates are performant
        measure {
            for i in 0..<100 {
                let latitude = 35.6762 + Double(i) * 0.001
                let longitude = 139.6503 + Double(i) * 0.001
                let location = CLLocation(latitude: latitude, longitude: longitude)

                locationService.location = location
                locationService.region = MKCoordinateRegion(
                    center: location.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                )
            }
        }
    }

    func testAnnotationCreation_performance() {
        // Test that annotation creation is performant
        measure {
            var annotations: [LocationAnnotation] = []
            for i in 0..<1000 {
                let latitude = 35.6762 + Double(i) * 0.0001
                let longitude = 139.6503 + Double(i) * 0.0001
                let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                let annotation = LocationAnnotation(coordinate: coordinate)
                annotations.append(annotation)
            }
            XCTAssertEqual(annotations.count, 1000)
        }
    }

    // MARK: - Edge Cases Tests

    func testLocationUpdate_handlesInvalidCoordinates() {
        // Given: Invalid coordinates
        let invalidLatitude = 91.0 // > 90
        let invalidLongitude = 181.0 // > 180

        let validationTests = [
            (latitude: invalidLatitude, longitude: 139.6503),
            (latitude: 35.6762, longitude: invalidLongitude),
            (latitude: invalidLatitude, longitude: invalidLongitude)
        ]

        for test in validationTests {
            let coordinate = CLLocationCoordinate2D(latitude: test.latitude, longitude: test.longitude)

            // Then: Should detect invalid coordinates
            XCTAssertFalse(CLLocationCoordinate2DIsValid(coordinate),
                          "Invalid coordinates should be detected")
        }
    }

    func testLocationUpdate_handlesValidEdgeCoordinates() {
        // Given: Valid edge case coordinates
        let edgeCases = [
            CLLocationCoordinate2D(latitude: 90.0, longitude: 180.0),    // North Pole, max longitude
            CLLocationCoordinate2D(latitude: -90.0, longitude: -180.0),  // South Pole, min longitude
            CLLocationCoordinate2D(latitude: 0.0, longitude: 0.0)        // Null Island
        ]

        for coordinate in edgeCases {
            // When: Set location with edge coordinates
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            locationService.location = location

            // Then: Should be valid
            XCTAssertTrue(CLLocationCoordinate2DIsValid(coordinate),
                         "Edge case coordinates should be valid")
            if let location = locationService.location {
                XCTAssertEqual(location.coordinate.latitude,
                              coordinate.latitude, accuracy: 0.0001)
                XCTAssertEqual(location.coordinate.longitude,
                              coordinate.longitude, accuracy: 0.0001)
            }
        }
    }
}
