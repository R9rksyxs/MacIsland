import XCTest
@testable import MacIslandCore

final class WeatherTests: XCTestCase {
    private let place = WeatherPlace(name: "Prueba", detail: "", latitude: 40.4, longitude: -3.7)

    // Medianoche local (UTC+1) del 2 de enero de 1970 = 1 de enero a las 23:00 UTC.
    private let json = """
    {"utc_offset_seconds":3600,"timezone":"Europe/Madrid",
     "current":{"temperature_2m":14.4,"weather_code":2,"is_day":1,"relative_humidity_2m":80,"wind_speed_10m":9},
     "hourly":{"time":[82800,86400,90000,93600],"temperature_2m":[10,11,null,13],"weather_code":[0,0,0,61],
               "precipitation_probability":[0,10,20,null],"is_day":[0,0,0,0]},
     "daily":{"time":[82800,169200],"temperature_2m_max":[15,16],"temperature_2m_min":[8,9],"weather_code":[3,61],
              "precipitation_probability_max":[20,90],"uv_index_max":[2,3],"sunrise":[110000,196000],"sunset":[140000,226000]}}
    """

    func testParsingSkipsMissingHoursAndKeepsLocalDates() throws {
        let report = try XCTUnwrap(OpenMeteo.report(Data(json.utf8), place: place, fetched: Date()))
        XCTAssertEqual(report.now.humidity, 80)
        XCTAssertEqual(report.hours.count, 3)
        XCTAssertEqual(report.days.first?.date, Date(timeIntervalSince1970: 86400 + 43200))
        XCTAssertEqual(report.upcomingDays(from: Date(timeIntervalSince1970: 90000)).count, 2)
        XCTAssertEqual(report.upcomingDays(from: Date(timeIntervalSince1970: 180000)).count, 1)
        XCTAssertEqual(report.upcomingHours(from: Date(timeIntervalSince1970: 87000), step: 1, count: 2).map { $0.temperature }, [11, 13])
    }

    func testGarbageIsRejectedAndSearchNeedsText() {
        XCTAssertNil(OpenMeteo.report(Data("{}".utf8), place: place, fetched: Date()))
        XCTAssertTrue(OpenMeteo.places(Data("[]".utf8)).isEmpty)
        XCTAssertNil(OpenMeteo.searchURL(" a "))
    }

    func testCodes() {
        XCTAssertEqual(WeatherCode.symbol(0, isDay: false), "moon.stars.fill")
        XCTAssertEqual(WeatherCode.sky(81), .rain)
        XCTAssertEqual(WeatherCode.text(95), "Tormenta")
    }

    /// Contrato real con el servicio. Sin red o con el servicio caído se omite.
    func testLiveServiceMatchesParser() async throws {
        func fetch(_ url: URL) async throws -> Data {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 429 || status >= 500 { throw XCTSkip("Servicio no disponible: \(status)") }
                return data
            } catch let error as URLError {
                throw XCTSkip("Sin red: \(error.localizedDescription)")
            }
        }
        let search = try XCTUnwrap(OpenMeteo.searchURL("Madrid"))
        let found = OpenMeteo.places(try await fetch(search))
        let madrid = try XCTUnwrap(found.first)
        let forecast = try XCTUnwrap(OpenMeteo.forecastURL(for: madrid))
        let data = try await fetch(forecast)
        let report = try XCTUnwrap(OpenMeteo.report(data, place: madrid, fetched: Date()),
                                   String(decoding: data.prefix(600), as: UTF8.self))
        XCTAssertEqual(report.upcomingDays(from: Date()).count, 5)
        XCTAssertEqual(report.upcomingHours(from: Date()).count, 8)
        // La primera fecha diaria debe ser hoy en la zona horaria del lugar.
        let local = DateFormatter()
        local.dateFormat = "yyyy-MM-dd"
        local.timeZone = report.timeZone
        let utc = DateFormatter()
        utc.dateFormat = "yyyy-MM-dd"
        utc.timeZone = TimeZone(secondsFromGMT: 0)
        let first = try XCTUnwrap(report.days.first)
        XCTAssertEqual(utc.string(from: first.date), local.string(from: Date()))
    }
}
