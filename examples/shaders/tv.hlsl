// Телевизор в комнате: корпус, подставка и светящийся экран.
//
// Экран не просто наклеенная картинка: в gScreen лежит текстура, в которую
// предыдущим проходом отрисован вращающийся кубик. Шейдер добавляет к ней то,
// что делает её похожей на экран телевизора, — скан-линии, виньетку и лёгкое
// свечение по краю.
//
// Один и тот же шейдер рисует и корпус, и экран: материал выбирается полем
// gMaterial. Два разных пайплайна с разными шейдерами здесь не нужны —
// геометрия у них одна и та же, а состояние конвейера совпадает.

cbuffer Globals : register(b0)
{
    float4x4 gViewProj;
    float4x4 gModel;
    float4   gCameraPos;
    float4   gLightDir;      // xyz — направление НА солнце
    float4   gMaterial;      // x — 0 корпус / 1 экран, y — время
    float4   gScreenTint;    // rgb — цвет свечения экрана
};

Texture2D    gAlbedo   : register(t0);
Texture2D    gNormal   : register(t1);
Texture2D    gOrm      : register(t2);
Texture2D    gScreen   : register(t3);   // кадр из рендера в текстуру
SamplerState gAniso    : register(s0);
SamplerState gScreenS  : register(s1);

struct VSInput
{
    float3 position : POSITION;
    float3 normal   : NORMAL;
    float2 texCoord : TEXCOORD0;
};

struct PSInput
{
    float4 position : SV_POSITION;
    float3 worldPos : TEXCOORD0;
    float3 normal   : TEXCOORD1;
    float2 texCoord : TEXCOORD2;
};

PSInput VSTv(VSInput input)
{
    PSInput output;
    float4 world = mul(gModel, float4(input.position, 1.0));
    output.worldPos = world.xyz;
    output.normal = mul((float3x3)gModel, input.normal);
    output.texCoord = input.texCoord;
    output.position = mul(gViewProj, world);
    return output;
}

float3 fresnelSchlick(float cosTheta, float3 f0)
{
    return f0 + (1.0 - f0) * pow(saturate(1.0 - cosTheta), 5.0);
}

float distributionGGX(float nDotH, float roughness)
{
    static const float PI = 3.14159265;
    float a  = roughness * roughness;
    float a2 = a * a;
    float d  = nDotH * nDotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float geometrySmith(float nDotV, float nDotL, float roughness)
{
    float r = roughness + 1.0;
    float k = (r * r) / 8.0;
    return (nDotV / (nDotV * (1.0 - k) + k)) * (nDotL / (nDotL * (1.0 - k) + k));
}

// Картинка с экрана: кадр из текстуры плюс то, что делает его экраном.
//
// Скан-линии идут с частотой пиксельной сетки, виньетка повторяет форму
// кинескопа, а свечение по краю имитирует подсветку люминофора. Всё это
// умножается на кадр, а не заменяет его: содержимое остаётся читаемым.
float3 screenImage(float2 uv)
{
    float3 image = gScreen.Sample(gScreenS, uv).rgb;

    // Пиксельная сетка: затемнение каждой второй строки. Частота привязана к
    // разрешению экрана телевизора, а не окна, — иначе при растяжении окна
    // полосы начнут мерцать.
    // scanline — не line: в HLSL line — ключевое слово (тип примитива).
    float scanline = 0.5 + 0.5 * sin(uv.y * 1080.0 * 3.14159265);
    image *= lerp(0.72, 1.0, scanline);

    // Виньетка: края кинескопа темнее середины.
    float2 d = uv - 0.5;
    float vignette = saturate(1.0 - dot(d, d) * 0.85);
    image *= lerp(0.55, 1.0, vignette);

    // Тёплый оттенок старого кинескопа и общий подъём яркости: экран
    // светится сам, а не отражает свет комнаты.
    image *= gScreenTint.rgb;
    return image;
}

float4 PSTv(PSInput input) : SV_TARGET
{
    bool isScreen = gMaterial.x > 0.5;

    float3 albedo    = gAlbedo.Sample(gAniso, input.texCoord).rgb;
    float3 tangentN  = gNormal.Sample(gAniso, input.texCoord).xyz * 2.0 - 1.0;
    float4 orm       = gOrm.Sample(gAniso, input.texCoord);
    float  roughness = clamp(orm.g, 0.04, 1.0);
    float  metallic  = orm.b;
    float  ao        = orm.r;

    float3 ng = normalize(input.normal);

    float3 dp1 = ddx(input.worldPos);
    float3 dp2 = ddy(input.worldPos);
    float2 duv1 = ddx(input.texCoord);
    float2 duv2 = ddy(input.texCoord);
    float3 dp2perp = cross(dp2, ng);
    float3 dp1perp = cross(ng, dp1);
    float3 tangent   = dp2perp * duv1.x + dp1perp * duv2.x;
    float3 bitangent = dp2perp * duv1.y + dp1perp * duv2.y;
    float invmax = rsqrt(max(max(dot(tangent, tangent),
                                 dot(bitangent, bitangent)), 1e-8));
    float3 n = normalize(tangent * (tangentN.x * invmax) +
                         bitangent * (tangentN.y * invmax) +
                         ng * tangentN.z);

    // Экран плоский: карта нормалей на нём только добавила бы стеклянность,
    // а нужен ровный светящийся прямоугольник.
    if (isScreen)
        n = ng;

    float3 v = normalize(gCameraPos.xyz - input.worldPos);
    float3 l = normalize(gLightDir.xyz);
    float3 h = normalize(v + l);

    float nDotL = saturate(dot(n, l));
    float nDotV = saturate(dot(n, v)) + 1e-4;
    float nDotH = saturate(dot(n, h));
    float vDotH = saturate(dot(v, h));

    float3 f0 = lerp(float3(0.04, 0.04, 0.04), albedo, metallic);
    float3 f  = fresnelSchlick(vDotH, f0);
    float  d  = distributionGGX(nDotH, roughness);
    float  g  = geometrySmith(nDotV, nDotL, roughness);
    float3 specular = (d * g * f) / max(4.0 * nDotV * nDotL, 1e-4);
    float3 kd = (1.0 - f) * (1.0 - metallic);

    float3 direct = (kd * albedo / 3.14159265 + specular) * nDotL;
    float hemi = ng.y * 0.5 + 0.5;
    float3 ambient = lerp(float3(0.10, 0.09, 0.09), float3(0.26, 0.30, 0.38),
                          hemi) * albedo * ao;
    float3 color = direct + ambient;

    if (isScreen)
    {
        // Экран светится сам, поэтому освещение комнаты к нему не применяется:
        // картинка из текстуры и есть цвет пикселя. Блик стекла добавляется
        // только от Fresnel — он виден на скользящих углах, а не заливает
        // экран белым пятном, как зеркальный член GGX на гладкой поверхности.
        float3 image = screenImage(input.texCoord);
        float3 glass = fresnelSchlick(nDotV, float3(0.04, 0.04, 0.04)) *
                       nDotL * 0.35;
        // Множитель меньше единицы: у кадра уже есть свой уровень яркости, и
        // «подкрутка» вверх превращала бы весь экран в белую заливку.
        color = image * 0.95 + glass;
    }

    color = color / (color + 1.0);
    return float4(pow(color, float3(1.0 / 2.2, 1.0 / 2.2, 1.0 / 2.2)), 1.0);
}
