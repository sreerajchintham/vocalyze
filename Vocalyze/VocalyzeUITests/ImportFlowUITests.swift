// MARK: - Import Flow UI Tests
import XCTest

/// UI Tests for the document import flow.
///
/// ## What UI Tests Do
/// - Launch the actual app
/// - Tap buttons, enter text, scroll
/// - Verify screens appear correctly
/// - Test full user journeys
///
/// ## When to Write UI Tests
/// - Critical user flows (import, playback, purchase)
/// - Regression-prone areas
/// - Onboarding flows
///
/// ## Running UI Tests
/// - Cmd+U to run all tests
/// - Select specific test and click play button
/// - Tests run on Simulator or real device
final class ImportFlowUITests: XCTestCase {
    
    var app: XCUIApplication!
    
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }
    
    override func tearDown() {
        app = nil
        super.tearDown()
    }
    
    // MARK: - Import Tab Tests
    
    func test_import_tab_exists() {
        // Navigate to library
        let libraryTab = app.tabBars.buttons["Library"]
        XCTAssertTrue(libraryTab.exists)
        libraryTab.tap()
        
        // Tap import button
        let importButton = app.navigationBars.buttons["plus"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 2))
    }
    
    func test_import_sheet_shows_options() {
        // Navigate to import
        app.tabBars.buttons["Library"].tap()
        app.navigationBars.buttons["plus"].tap()
        
        // Verify import options exist
        let textTab = app.buttons["Text"]
        let urlTab = app.buttons["URL"]
        
        XCTAssertTrue(textTab.waitForExistence(timeout: 2))
        XCTAssertTrue(urlTab.exists)
    }
    
    func test_text_import_flow() {
        // Navigate to import
        app.tabBars.buttons["Library"].tap()
        app.navigationBars.buttons["plus"].tap()
        
        // Select text import
        app.buttons["Text"].tap()
        
        // Enter text
        let titleField = app.textFields["Document title"]
        if titleField.waitForExistence(timeout: 2) {
            titleField.tap()
            titleField.typeText("Test Document")
        }
        
        // Verify import button exists
        let importButton = app.buttons["Import"]
        XCTAssertTrue(importButton.exists)
    }
    
    // MARK: - Library Tests
    
    func test_library_shows_documents() {
        // Navigate to library
        app.tabBars.buttons["Library"].tap()
        
        // The library should show (sample documents or empty state)
        let libraryTitle = app.navigationBars["My Library"]
        XCTAssertTrue(libraryTitle.waitForExistence(timeout: 2))
    }
    
    func test_document_can_be_opened() {
        // Navigate to library
        app.tabBars.buttons["Library"].tap()
        
        // Wait for documents to load
        sleep(1)
        
        // If there are documents, tap the first one
        let cells = app.cells
        if cells.count > 0 {
            cells.firstMatch.tap()
            
            // Verify reader opened
            let playButton = app.buttons["play.fill"]
            XCTAssertTrue(playButton.waitForExistence(timeout: 2) || 
                         app.buttons["pause.fill"].waitForExistence(timeout: 2))
        }
    }
    
    // MARK: - Settings Tests
    
    func test_settings_accessible() {
        // Navigate to settings
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.exists)
        settingsTab.tap()
        
        // Verify settings screen
        let settingsTitle = app.navigationBars["Settings"]
        XCTAssertTrue(settingsTitle.waitForExistence(timeout: 2))
    }
}

// MARK: - Accessibility Tests
/// Tests that verify VoiceOver accessibility.
final class AccessibilityUITests: XCTestCase {
    
    var app: XCUIApplication!
    
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }
    
    func test_playback_controls_have_accessibility_labels() {
        // Navigate to library and open a document
        app.tabBars.buttons["Library"].tap()
        sleep(1)
        
        let cells = app.cells
        guard cells.count > 0 else { return }
        
        cells.firstMatch.tap()
        sleep(1)
        
        // Check accessibility labels on controls
        // These should exist based on our accessibility implementation
        let playButton = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Play' OR label CONTAINS[c] 'Pause'")).firstMatch
        XCTAssertTrue(playButton.waitForExistence(timeout: 3))
    }
}
