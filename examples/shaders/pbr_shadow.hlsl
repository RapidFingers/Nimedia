// Проход карты теней: сцена рисуется из точки солнца, пишется только глубина.
//
// Пиксельный шейдер всё равно нужен: у Nimedia проход рендера требует
// цветовую цель (крошечную заглушку), а Direct3D 11 без пиксельного шейдера
// не станет рисовать в неё вообще ничего.
//
// Блок CBUFFER повторяет раскладку основного шейдера сцены: один и тот же
// буфер униформы передаётся в оба прохода, и смещения полей обязаны совпадать.

cbuffer Globals : register(b0)
{
    float4x4 gViewProj;
    float4x4 gModel;
    float4x4 gLightViewProj;
    float4   gCameraPos;
    float4   gLightDir;
    float4   gLightColor;
    float4   gSkyColor;
    float4   gGroundColor;
    float4   gParams;
};

// Вход объявлен ровно как элемент ввода конвейера тени (только позиция).
// Direct3D 11 требует, чтобы input layout и сигнатура вершинного шейдера
// совпадали полностью: лишняя семантика в шейдере — E_INVALIDARG, хотя
// данные в буфере вершин есть.
struct VSShadowInput
{
    float3 position : POSITION;
};

struct VSShadowOutput
{
    float4 position : SV_POSITION;
};

VSShadowOutput VSShadow(VSShadowInput input)
{
    VSShadowOutput output;
    float4 world = mul(gModel, float4(input.position, 1.0));
    output.position = mul(gLightViewProj, world);
    return output;
}

float4 PSShadow(VSShadowOutput input) : SV_TARGET
{
    return float4(0.0, 0.0, 0.0, 1.0);
}
