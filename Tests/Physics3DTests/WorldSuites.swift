//
//  WorldSuites.swift
//  Physics3DTests
//

import Testing

/// Every suite that creates worlds runs inside this one, one test at a time.
///
/// Box3D and the port both keep their worlds in a global array that is not
/// safe to use from several threads, and the tests compare world ids, which
/// depend on which slots earlier tests used. Swift Testing runs suites in
/// parallel unless they share a serialized parent.
@Suite(.serialized) struct WorldSuites {}
