//======================================================================
// MARK: - MapPerformanceTests.swift
// Purpose: Map and location features performance tests
// Path: DoCoTests/Performance/MapPerformanceTests.swift
//======================================================================

import XCTest
import MapKit
import CoreLocation
@testable import DoCo

@MainActor
final class MapPerformanceTests: XCTestCase {

    // MARK: - Test Properties
    var mapManager: MapManager!
    var mapLocationService: MapLocationService!

    // MARK: - Setup & Teardown
    override func setUp() {
        super.setUp()
        mapManager = MapManager()
        mapLocationService = MapLocationService()
    }

    override func tearDown() {
        mapManager = nil
        mapLocationService = nil
        super.tearDown()
    }

    // MARK: - Display Mode Performance Tests

    func testDisplayMode_calculation_performance() {
        // Given: Various zoom levels
        let zoomLevels = [0.01, 0.05, 0.1, 0.5, 1.0, 5.0, 10.0]

        // When: Measure display mode calculation performance
        measure {
            for zoomLevel in zoomLevels {
                mapManager.region.span = MKCoordinateSpan(latitudeDelta: zoomLevel, longitudeDelta: zoomLevel)
                _ = mapManager.currentDisplayMode
            }
        }

        // Performance expectation: < 0.001 seconds for 7 calculations
    }

    func testDisplayMode_perPostCalculation_performance() {
        // Given: 100 posts with different content types
        let posts = (0..<100).map { i in
            Post(
                location: CLLocationCoordinate2D(latitude: 35.6762 + Double(i) * 0.01, longitude: 139.6503),
                locationName: "Location \(i)",
                imageData: i % 2 == 0 ? Data([0x00]) : nil, // Half with images
                text: "Post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = posts

        // When: Measure per-post display mode calculation
        measure {
            for post in posts {
                _ = mapManager.displayMode(for: post)
            }
        }

        // Performance expectation: < 0.01 seconds for 100 posts
    }

    func testDisplayMode_thresholdComparison_performance() {
        // Given: 1000 posts
        let posts = (0..<1000).map { i in
            Post(
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                text: "Post \(i)",
                authorName: "User",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = posts

        // When: Measure threshold comparison performance
        measure {
            // Simulate zoom level changes with display mode checks
            for zoomLevel in stride(from: 0.01, through: 10.0, by: 0.5) {
                mapManager.region.span = MKCoordinateSpan(latitudeDelta: zoomLevel, longitudeDelta: zoomLevel)
                _ = mapManager.currentDisplayMode
                _ = mapManager.visiblePosts
            }
        }

        // Performance expectation: < 0.1 seconds
    }

    // MARK: - Post Filtering Performance Tests

    func testVisiblePosts_filtering_performance() {
        // Given: Large number of posts (1000)
        let posts = (0..<1000).map { i in
            Post(
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                text: "Post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)",
                likeCount: i % 10 // Varying like counts
            )
        }

        mapManager.posts = posts

        // When: Measure visible posts filtering at different zoom levels
        measure {
            // Full size mode
            mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
            _ = mapManager.visiblePosts

            // Thumbnail mode
            mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)
            _ = mapManager.visiblePosts

            // Dot mode
            mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.8, longitudeDelta: 0.8)
            _ = mapManager.visiblePosts

            // Cluster mode
            mapManager.region.span = MKCoordinateSpan(latitudeDelta: 10.0, longitudeDelta: 10.0)
            _ = mapManager.visiblePosts
        }

        // Performance expectation: < 0.05 seconds for all filtering operations
    }

    func testVisiblePosts_sortingAndLimiting_performance() {
        // Given: Posts with varying engagement
        let posts = (0..<5000).map { i in
            Post(
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                text: "Post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)",
                likeCount: Int.random(in: 0...100),
                isAnonymous: Bool.random()
            )
        }

        mapManager.posts = posts
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3) // Thumbnail mode

        // When: Measure sorting and limiting performance
        measure {
            _ = mapManager.visiblePosts
        }

        // Performance expectation: < 0.1 seconds for 5000 posts
    }

    // MARK: - Coordinate Offset Performance Tests

    func testCoordinateOffset_calculation_performance() {
        // Given: Various screen heights and pixel offsets
        let screenHeights: [CGFloat] = [667, 736, 812, 844, 896, 926]
        let pixelOffsets: [CGFloat] = [-200, -100, 0, 100, 200]

        // When: Measure coordinate offset calculation performance
        measure {
            for screenHeight in screenHeights {
                for pixelOffset in pixelOffsets {
                    _ = mapManager.coordinateOffset(verticalPixels: pixelOffset, screenHeight: screenHeight)
                }
            }
        }

        // Performance expectation: < 0.001 seconds for 30 calculations
    }

    func testCoordinateOffset_massiveCalculations_performance() {
        // Given: Many offset calculations (simulating rapid map dragging)
        let screenHeight: CGFloat = 844

        // When: Measure performance of 1000 offset calculations
        measure {
            for i in 0..<1000 {
                let offset = CGFloat(i % 400) - 200 // -200 to +200
                _ = mapManager.coordinateOffset(verticalPixels: offset, screenHeight: screenHeight)
            }
        }

        // Performance expectation: < 0.01 seconds for 1000 calculations
    }

    // MARK: - Location Service Performance Tests

    func testLocationService_multipleUpdates_performance() {
        // Given: Multiple location updates
        let locations = (0..<100).map { i in
            CLLocation(latitude: 35.6762 + Double(i) * 0.001, longitude: 139.6503)
        }

        // When: Measure location update performance
        measure {
            for location in locations {
                mapLocationService.location = location
                mapLocationService.region = MKCoordinateRegion(
                    center: location.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                )
            }
        }

        // Performance expectation: < 0.05 seconds for 100 updates
    }

    func testLocationService_annotationCreation_performance() {
        // Given: Rapid annotation creation (simulating movement)

        // When: Measure annotation creation performance
        measure {
            for i in 0..<1000 {
                let location = CLLocation(
                    latitude: 35.6762 + Double(i) * 0.0001,
                    longitude: 139.6503
                )
                // Update location instead of annotations (annotations are managed internally)
                mapLocationService.location = location
            }
        }

        // Performance expectation: < 0.02 seconds for 1000 annotations
    }

    // MARK: - Cluster Update Performance Tests

    func testClusterUpdate_largePosts_performance() {
        // Given: Large number of posts for clustering
        let posts = (0..<10000).map { i in
            Post(
                location: CLLocationCoordinate2D(
                    latitude: 35.6762 + Double(i % 100) * 0.01,
                    longitude: 139.6503 + Double(i / 100) * 0.01
                ),
                locationName: "Location",
                text: "Post",
                authorName: "User",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = posts
        mapManager.region.span = MKCoordinateSpan(latitudeDelta: 10.0, longitudeDelta: 10.0) // Cluster mode

        // When: Measure cluster update performance
        measure {
            mapManager.updateClusters()
        }

        // Performance expectation: < 0.5 seconds for 10K posts
    }

    // MARK: - Focus on Location Performance Tests

    func testFocusOnLocation_performance() {
        // Given: Multiple location focuses

        // When: Measure focus on location performance
        measure {
            for i in 0..<50 {
                let location = CLLocationCoordinate2D(
                    latitude: 35.6762 + Double(i) * 0.01,
                    longitude: 139.6503
                )
                mapManager.focusOnLocation(location, zoomLevel: 0.01)
            }
        }

        // Performance expectation: < 0.05 seconds for 50 focus operations
    }

    func testFocusOnLocation_withAnimations_performance() {
        // Given: Multiple focus operations with different zoom levels
        let zoomLevels = [0.005, 0.01, 0.05, 0.1, 0.5]

        // When: Measure focus with various zoom levels
        measure {
            for zoomLevel in zoomLevels {
                let location = CLLocationCoordinate2D(latitude: 35.6895, longitude: 139.6917)
                mapManager.focusOnLocation(location, zoomLevel: zoomLevel)
            }
        }

        // Performance expectation: < 0.01 seconds for 5 focus operations
    }

    // MARK: - Post Opacity Calculation Performance Tests

    func testPostOpacity_calculation_performance() {
        // Given: 500 posts
        let posts = (0..<500).map { i in
            Post(
                id: UUID(),
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                text: "Post \(i)",
                authorName: "User",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = posts

        // When: Measure opacity calculation performance
        measure {
            for post in posts {
                _ = mapManager.getPostOpacity(for: post.id)
            }
        }

        // Performance expectation: < 0.01 seconds for 500 opacity checks
    }

    // MARK: - Adjusted Position Calculation Performance Tests

    func testAdjustedPosition_calculation_performance() {
        // Given: Posts needing position adjustment
        let posts = (0..<200).map { i in
            Post(
                id: UUID(),
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                text: "Post \(i)",
                authorName: "User",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = posts

        // When: Measure adjusted position calculation
        measure {
            for post in posts {
                let originalLocation = post.location
                _ = mapManager.getAdjustedPosition(for: post.id, originalLocation: originalLocation)
            }
        }

        // Performance expectation: < 0.02 seconds for 200 position adjustments
    }

    // MARK: - Has Image Content Performance Tests

    func testHasImageContent_check_performance() {
        // Given: 1000 posts with mixed content
        let posts = (0..<1000).map { i in
            Post(
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                imageData: i % 3 == 0 ? Data([0x00]) : nil,
                imageUrl: i % 3 == 1 ? "https://example.com/image.jpg" : nil,
                text: "Post \(i)",
                authorName: "User",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = posts

        // When: Measure image content check performance
        measure {
            for post in posts {
                _ = mapManager.hasImageContent(post)
            }
        }

        // Performance expectation: < 0.005 seconds for 1000 checks
    }

    // MARK: - Memory Usage Tests

    func testMapManager_memoryUsage_withLargePosts() {
        // Given: Memory measurement
        let initialMemory = getMemoryUsage()

        // When: Load large number of posts
        let posts = (0..<10000).map { i in
            autoreleasepool {
                Post(
                    location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                    locationName: "Location \(i)",
                    text: "Post content \(i)",
                    authorName: "User\(i)",
                    authorId: "user\(i)"
                )
            }
        }

        mapManager.posts = posts

        // Then: Check memory growth
        let finalMemory = getMemoryUsage()
        let memoryGrowth = finalMemory - initialMemory

        // Memory growth should be reasonable (< 100MB for 10K posts)
        XCTAssertLessThan(memoryGrowth, 100_000_000, "Memory growth should be under 100MB for 10K posts")
    }

    func testLocationService_memoryUsage_withManyUpdates() {
        // Given: Initial memory
        let initialMemory = getMemoryUsage()

        // When: Perform many location updates
        for i in 0..<5000 {
            autoreleasepool {
                let location = CLLocation(
                    latitude: 35.6762 + Double(i) * 0.0001,
                    longitude: 139.6503
                )
                mapLocationService.location = location
                // Note: annotations are managed internally by MapLocationService
            }
        }

        // Then: Check memory growth
        let finalMemory = getMemoryUsage()
        let memoryGrowth = finalMemory - initialMemory

        // Memory should not grow excessively (< 30MB)
        XCTAssertLessThan(memoryGrowth, 30_000_000, "Memory growth should be under 30MB for location updates")
    }

    // MARK: - Real-World Scenario Performance Tests

    func testRealWorld_mapDragWithPostUpdates_performance() {
        // Given: Realistic scenario - user drags map with posts visible
        let posts = (0..<500).map { i in
            Post(
                location: CLLocationCoordinate2D(
                    latitude: 35.6762 + Double(i % 20) * 0.01,
                    longitude: 139.6503 + Double(i / 20) * 0.01
                ),
                locationName: "Location",
                text: "Post \(i)",
                authorName: "User\(i)",
                authorId: "user\(i)",
                likeCount: Int.random(in: 0...50)
            )
        }

        mapManager.posts = posts

        // When: Simulate map dragging (changing region 20 times)
        measure {
            for i in 0..<20 {
                mapManager.region.center = CLLocationCoordinate2D(
                    latitude: 35.6762 + Double(i) * 0.01,
                    longitude: 139.6503 + Double(i) * 0.01
                )
                _ = mapManager.visiblePosts
                _ = mapManager.currentDisplayMode
            }
        }

        // Performance expectation: < 0.1 seconds for 20 map updates
    }

    func testRealWorld_zoomWithDisplayModeChanges_performance() {
        // Given: Posts and various zoom levels
        let posts = (0..<300).map { i in
            Post(
                location: CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503),
                locationName: "Location",
                imageData: i % 2 == 0 ? Data([0x00]) : nil,
                text: "Post \(i)",
                authorName: "User",
                authorId: "user\(i)"
            )
        }

        mapManager.posts = posts

        // When: Simulate zoom in/out sequence
        measure {
            let zoomSequence = [0.02, 0.05, 0.1, 0.3, 0.5, 1.0, 5.0, 10.0, 1.0, 0.1, 0.02]
            for zoomLevel in zoomSequence {
                mapManager.region.span = MKCoordinateSpan(latitudeDelta: zoomLevel, longitudeDelta: zoomLevel)
                _ = mapManager.currentDisplayMode
                _ = mapManager.visiblePosts
            }
        }

        // Performance expectation: < 0.05 seconds for zoom sequence
    }

    // MARK: - Helper Methods

    private func getMemoryUsage() -> Int64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size)/4

        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_,
                         task_flavor_t(MACH_TASK_BASIC_INFO),
                         $0,
                         &count)
            }
        }

        if kerr == KERN_SUCCESS {
            return Int64(info.resident_size)
        } else {
            return 0
        }
    }
}
