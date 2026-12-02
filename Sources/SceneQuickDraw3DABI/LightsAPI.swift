// QD3DLight.h: ambient, directional, point and spot lights.

import CQuickDraw3D
import SceneQuickDraw3D

// MARK: - Conversions

extension Q3LightData {
    init(_ data: TQ3LightData) {
        self.init(isOn: data.isOn.isTrue, brightness: data.brightness, color: data.color.q3)
    }
}

extension TQ3LightData {
    init(_ data: Q3LightData) {
        self.init(isOn: TQ3Boolean(data.isOn), brightness: data.brightness, color: TQ3ColorRGB(data.color))
    }
}

private func attenuation(_ value: TQ3AttenuationType) throws(Q3Error) -> Q3AttenuationType {
    try enumValue(value.rawValue)
}

/// QuickDraw 3D's fall-offs, none to cosine: Quesa's smooth cubic is refused.
private func fallOff(_ value: TQ3FallOffType) throws(Q3Error) -> Q3FallOffType {
    let fallOff: Q3FallOffType = try enumValue(value.rawValue)
    guard fallOff != .smoothCubic else { throw .parameterOutOfRange }
    return fallOff
}

// MARK: - Lights

/// A spot light's parts, which the point and directional lights share some of.
private struct Spot {
    var location = Q3Point3D.zero
    var direction = Q3Vector3D.zero
    var hotAngle: Float = 0
    var outerAngle: Float = 0
    var fallOff = Q3FallOffType.none
    var attenuation = Q3AttenuationType.none
    var castsShadows = false
}

private func spot(_ kind: Q3Light.Kind) -> Spot {
    switch kind {
    case .ambient:
        Spot()
    case .directional(let direction, let castsShadows):
        Spot(direction: direction, castsShadows: castsShadows)
    case .point(let location, let attenuation, let castsShadows):
        Spot(location: location, attenuation: attenuation, castsShadows: castsShadows)
    case .spot(let location, let direction, let hotAngle, let outerAngle, let fallOff, let attenuation, let castsShadows):
        Spot(location: location, direction: direction, hotAngle: hotAngle, outerAngle: outerAngle, fallOff: fallOff,
             attenuation: attenuation, castsShadows: castsShadows)
    }
}

/// The kind of the same type as `kind`, with the parts `spot` gives.
private func kind(like kind: Q3Light.Kind, _ spot: Spot) -> Q3Light.Kind {
    switch kind {
    case .ambient: .ambient
    case .directional: .directional(direction: spot.direction, castsShadows: spot.castsShadows)
    case .point: .point(location: spot.location, attenuation: spot.attenuation, castsShadows: spot.castsShadows)
    case .spot:
        .spot(location: spot.location, direction: spot.direction, hotAngle: spot.hotAngle, outerAngle: spot.outerAngle,
              fallOff: spot.fallOff, attenuation: spot.attenuation, castsShadows: spot.castsShadows)
    }
}

private func light(_ handle: TQ3LightObject) throws(Q3Error) -> Q3Light {
    try object(handle, as: Q3Light.self)
}

private func newLight(_ make: () throws(Q3Error) -> Q3Light) -> TQ3LightObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3LightObject? in handle(try make()) }
}

/// Reads a light's parts, after checking the light is of the type the function takes.
private func read(_ handle: TQ3LightObject, _ type: Q3ObjectType, _ read: (Q3LightData, Spot) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let light = try object(handle, as: Q3Light.self, leaf: type)
        read(light.data, spot(light.kind))
    }
}

/// Changes a light's parts, after checking the light is of the type the function takes.
private func change(_ handle: TQ3LightObject, _ type: Q3ObjectType, _ change: (inout Spot) throws(Q3Error) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let light = try object(handle, as: Q3Light.self, leaf: type)
        var parts = spot(light.kind)
        try change(&parts)
        light.kind = kind(like: light.kind, parts)
    }
}

@c @implementation
public func Q3Light_GetType(_ light: TQ3LightObject) -> TQ3ObjectType {
    subtype(of: light, below: .light)
}

@c @implementation
public func Q3Light_GetState(_ light: TQ3LightObject, _ isOn: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in isOn.pointee = TQ3Boolean(try SceneQuickDraw3DABI.light(light).data.isOn) }
}

@c @implementation
public func Q3Light_GetBrightness(_ light: TQ3LightObject, _ brightness: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in brightness.pointee = try SceneQuickDraw3DABI.light(light).data.brightness }
}

@c @implementation
public func Q3Light_GetColor(_ light: TQ3LightObject, _ color: UnsafeMutablePointer<TQ3ColorRGB>) -> TQ3Status {
    attempt { () throws(Q3Error) in color.pointee = TQ3ColorRGB(try SceneQuickDraw3DABI.light(light).data.color) }
}

@c @implementation
public func Q3Light_SetState(_ light: TQ3LightObject, _ isOn: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.light(light).data.isOn = isOn.isTrue }
}

@c @implementation
public func Q3Light_SetBrightness(_ light: TQ3LightObject, _ brightness: Float) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.light(light).data.brightness = brightness }
}

@c @implementation
public func Q3Light_SetColor(_ light: TQ3LightObject, _ color: UnsafePointer<TQ3ColorRGB>) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.light(light).data.color = color.pointee.q3 }
}

@c @implementation
public func Q3Light_GetData(_ light: TQ3LightObject, _ lightData: UnsafeMutablePointer<TQ3LightData>) -> TQ3Status {
    attempt { () throws(Q3Error) in lightData.pointee = TQ3LightData(try SceneQuickDraw3DABI.light(light).data) }
}

@c @implementation
public func Q3Light_SetData(_ light: TQ3LightObject, _ lightData: UnsafePointer<TQ3LightData>) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.light(light).data = Q3LightData(lightData.pointee) }
}

// MARK: - Ambient

@c @implementation
public func Q3AmbientLight_New(_ lightData: UnsafePointer<TQ3LightData>) -> TQ3LightObject? {
    newLight { Q3Light(.ambient, data: Q3LightData(lightData.pointee)) }
}

@c @implementation
public func Q3AmbientLight_GetData(_ light: TQ3LightObject, _ lightData: UnsafeMutablePointer<TQ3LightData>) -> TQ3Status {
    read(light, .ambientLight) { data, _ in lightData.pointee = TQ3LightData(data) }
}

@c @implementation
public func Q3AmbientLight_SetData(_ light: TQ3LightObject, _ lightData: UnsafePointer<TQ3LightData>) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(light, as: Q3Light.self, leaf: .ambientLight).data = Q3LightData(lightData.pointee) }
}

// MARK: - Directional

@c @implementation
public func Q3DirectionalLight_New(_ directionalLightData: UnsafePointer<TQ3DirectionalLightData>) -> TQ3LightObject? {
    let data = directionalLightData.pointee
    return newLight {
        Q3Light(.directional(direction: data.direction.q3, castsShadows: data.castsShadows.isTrue), data: Q3LightData(data.lightData))
    }
}

@c @implementation
public func Q3DirectionalLight_GetCastShadowsState(_ light: TQ3LightObject, _ castsShadows: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    read(light, .directionalLight) { castsShadows.pointee = TQ3Boolean($1.castsShadows) }
}

@c @implementation
public func Q3DirectionalLight_GetDirection(_ light: TQ3LightObject, _ direction: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(light, .directionalLight) { direction.pointee = TQ3Vector3D($1.direction) }
}

@c @implementation
public func Q3DirectionalLight_SetCastShadowsState(_ light: TQ3LightObject, _ castsShadows: TQ3Boolean) -> TQ3Status {
    change(light, .directionalLight) { $0.castsShadows = castsShadows.isTrue }
}

@c @implementation
public func Q3DirectionalLight_SetDirection(_ light: TQ3LightObject, _ direction: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(light, .directionalLight) { $0.direction = direction.pointee.q3 }
}

@c @implementation
public func Q3DirectionalLight_GetData(_ light: TQ3LightObject,
                                       _ directionalLightData: UnsafeMutablePointer<TQ3DirectionalLightData>) -> TQ3Status {
    read(light, .directionalLight) { data, parts in
        directionalLightData.pointee = TQ3DirectionalLightData(lightData: TQ3LightData(data), castsShadows: TQ3Boolean(parts.castsShadows),
                                                               direction: TQ3Vector3D(parts.direction))
    }
}

@c @implementation
public func Q3DirectionalLight_SetData(_ light: TQ3LightObject,
                                       _ directionalLightData: UnsafePointer<TQ3DirectionalLightData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let object = try object(light, as: Q3Light.self, leaf: .directionalLight)
        let data = directionalLightData.pointee
        object.data = Q3LightData(data.lightData)
        object.kind = .directional(direction: data.direction.q3, castsShadows: data.castsShadows.isTrue)
    }
}

// MARK: - Point

private func pointKind(_ data: TQ3PointLightData) throws(Q3Error) -> Q3Light.Kind {
    .point(location: data.location.q3, attenuation: try attenuation(data.attenuation), castsShadows: data.castsShadows.isTrue)
}

@c @implementation
public func Q3PointLight_New(_ pointLightData: UnsafePointer<TQ3PointLightData>) -> TQ3LightObject? {
    let data = pointLightData.pointee
    return newLight { () throws(Q3Error) in Q3Light(try pointKind(data), data: Q3LightData(data.lightData)) }
}

@c @implementation
public func Q3PointLight_GetCastShadowsState(_ light: TQ3LightObject, _ castsShadows: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    read(light, .pointLight) { castsShadows.pointee = TQ3Boolean($1.castsShadows) }
}

@c @implementation
public func Q3PointLight_GetAttenuation(_ light: TQ3LightObject, _ attenuation: UnsafeMutablePointer<TQ3AttenuationType>) -> TQ3Status {
    read(light, .pointLight) { attenuation.pointee = TQ3AttenuationType(rawValue: $1.attenuation.rawValue) }
}

@c @implementation
public func Q3PointLight_GetLocation(_ light: TQ3LightObject, _ location: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(light, .pointLight) { location.pointee = TQ3Point3D($1.location) }
}

@c @implementation
public func Q3PointLight_GetData(_ light: TQ3LightObject, _ pointLightData: UnsafeMutablePointer<TQ3PointLightData>) -> TQ3Status {
    read(light, .pointLight) { data, parts in
        pointLightData.pointee = TQ3PointLightData(lightData: TQ3LightData(data), castsShadows: TQ3Boolean(parts.castsShadows),
                                                   attenuation: TQ3AttenuationType(rawValue: parts.attenuation.rawValue),
                                                   location: TQ3Point3D(parts.location))
    }
}

@c @implementation
public func Q3PointLight_SetCastShadowsState(_ light: TQ3LightObject, _ castsShadows: TQ3Boolean) -> TQ3Status {
    change(light, .pointLight) { $0.castsShadows = castsShadows.isTrue }
}

@c @implementation
public func Q3PointLight_SetAttenuation(_ light: TQ3LightObject, _ attenuation: TQ3AttenuationType) -> TQ3Status {
    change(light, .pointLight) { parts throws(Q3Error) in parts.attenuation = try SceneQuickDraw3DABI.attenuation(attenuation) }
}

@c @implementation
public func Q3PointLight_SetLocation(_ light: TQ3LightObject, _ location: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(light, .pointLight) { $0.location = location.pointee.q3 }
}

@c @implementation
public func Q3PointLight_SetData(_ light: TQ3LightObject, _ pointLightData: UnsafePointer<TQ3PointLightData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let object = try object(light, as: Q3Light.self, leaf: .pointLight)
        let kind = try pointKind(pointLightData.pointee)
        object.data = Q3LightData(pointLightData.pointee.lightData)
        object.kind = kind
    }
}

// MARK: - Spot

private func spotKind(_ data: TQ3SpotLightData) throws(Q3Error) -> Q3Light.Kind {
    .spot(location: data.location.q3, direction: data.direction.q3, hotAngle: data.hotAngle, outerAngle: data.outerAngle,
          fallOff: try fallOff(data.fallOff), attenuation: try attenuation(data.attenuation), castsShadows: data.castsShadows.isTrue)
}

@c @implementation
public func Q3SpotLight_New(_ spotLightData: UnsafePointer<TQ3SpotLightData>) -> TQ3LightObject? {
    let data = spotLightData.pointee
    return newLight { () throws(Q3Error) in Q3Light(try spotKind(data), data: Q3LightData(data.lightData)) }
}

@c @implementation
public func Q3SpotLight_GetCastShadowsState(_ light: TQ3LightObject, _ castsShadows: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    read(light, .spotLight) { castsShadows.pointee = TQ3Boolean($1.castsShadows) }
}

@c @implementation
public func Q3SpotLight_GetAttenuation(_ light: TQ3LightObject, _ attenuation: UnsafeMutablePointer<TQ3AttenuationType>) -> TQ3Status {
    read(light, .spotLight) { attenuation.pointee = TQ3AttenuationType(rawValue: $1.attenuation.rawValue) }
}

@c @implementation
public func Q3SpotLight_GetLocation(_ light: TQ3LightObject, _ location: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(light, .spotLight) { location.pointee = TQ3Point3D($1.location) }
}

@c @implementation
public func Q3SpotLight_GetDirection(_ light: TQ3LightObject, _ direction: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(light, .spotLight) { direction.pointee = TQ3Vector3D($1.direction) }
}

@c @implementation
public func Q3SpotLight_GetHotAngle(_ light: TQ3LightObject, _ hotAngle: UnsafeMutablePointer<Float>) -> TQ3Status {
    read(light, .spotLight) { hotAngle.pointee = $1.hotAngle }
}

@c @implementation
public func Q3SpotLight_GetOuterAngle(_ light: TQ3LightObject, _ outerAngle: UnsafeMutablePointer<Float>) -> TQ3Status {
    read(light, .spotLight) { outerAngle.pointee = $1.outerAngle }
}

@c @implementation
public func Q3SpotLight_GetFallOff(_ light: TQ3LightObject, _ fallOff: UnsafeMutablePointer<TQ3FallOffType>) -> TQ3Status {
    read(light, .spotLight) { fallOff.pointee = TQ3FallOffType(rawValue: $1.fallOff.rawValue) }
}

@c @implementation
public func Q3SpotLight_GetData(_ light: TQ3LightObject, _ spotLightData: UnsafeMutablePointer<TQ3SpotLightData>) -> TQ3Status {
    read(light, .spotLight) { data, parts in
        spotLightData.pointee = TQ3SpotLightData(
            lightData: TQ3LightData(data), castsShadows: TQ3Boolean(parts.castsShadows),
            attenuation: TQ3AttenuationType(rawValue: parts.attenuation.rawValue), location: TQ3Point3D(parts.location),
            direction: TQ3Vector3D(parts.direction), hotAngle: parts.hotAngle, outerAngle: parts.outerAngle,
            fallOff: TQ3FallOffType(rawValue: parts.fallOff.rawValue))
    }
}

@c @implementation
public func Q3SpotLight_SetCastShadowsState(_ light: TQ3LightObject, _ castsShadows: TQ3Boolean) -> TQ3Status {
    change(light, .spotLight) { $0.castsShadows = castsShadows.isTrue }
}

@c @implementation
public func Q3SpotLight_SetAttenuation(_ light: TQ3LightObject, _ attenuation: TQ3AttenuationType) -> TQ3Status {
    change(light, .spotLight) { parts throws(Q3Error) in parts.attenuation = try SceneQuickDraw3DABI.attenuation(attenuation) }
}

@c @implementation
public func Q3SpotLight_SetLocation(_ light: TQ3LightObject, _ location: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(light, .spotLight) { $0.location = location.pointee.q3 }
}

@c @implementation
public func Q3SpotLight_SetDirection(_ light: TQ3LightObject, _ direction: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(light, .spotLight) { $0.direction = direction.pointee.q3 }
}

@c @implementation
public func Q3SpotLight_SetHotAngle(_ light: TQ3LightObject, _ hotAngle: Float) -> TQ3Status {
    change(light, .spotLight) { $0.hotAngle = hotAngle }
}

@c @implementation
public func Q3SpotLight_SetOuterAngle(_ light: TQ3LightObject, _ outerAngle: Float) -> TQ3Status {
    change(light, .spotLight) { $0.outerAngle = outerAngle }
}

@c @implementation
public func Q3SpotLight_SetFallOff(_ light: TQ3LightObject, _ fallOff: TQ3FallOffType) -> TQ3Status {
    change(light, .spotLight) { parts throws(Q3Error) in parts.fallOff = try SceneQuickDraw3DABI.fallOff(fallOff) }
}

@c @implementation
public func Q3SpotLight_SetData(_ light: TQ3LightObject, _ spotLightData: UnsafePointer<TQ3SpotLightData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let object = try object(light, as: Q3Light.self, leaf: .spotLight)
        let kind = try spotKind(spotLightData.pointee)
        object.data = Q3LightData(spotLightData.pointee.lightData)
        object.kind = kind
    }
}
