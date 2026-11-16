// PBR-шейдер сцены: деревянный кубик на каменной платформе.
//
// Один и тот же CBUFFER используется в двух проходах — карта теней и сама
// сцена. Поля только float4/float4x4: такое выравнивание одинаково в HLSL и
// в std140, поэтому блок не приходится дублировать под разные API.
//
// Матрицы приходят в column-major — ровно так, как их собирает gfx/math.
// HLSL по умолчанию укладывает float4x4 по столбцам, поэтому mul(M, v)
// читает память без транспонирования.

cbuffer Globals : register(b0)
{
    float4x4 gViewProj;        // проекция * вид
    float4x4 gModel;           // модель -> мир
    float4x4 gLightViewProj;   // мир -> клип для света
    float4   gCameraPos;       // xyz — позиция камеры
    float4   gLightDir;        // xyz — направление НА солнце
    float4   gLightColor;      // rgb  — цвет и сила солнца
    float4   gSkyColor;        // rgb  — рассеянный свет сверху
    float4   gGroundColor;     // rgb  — рассеянный свет снизу
    float4   gParams;          // x — время, y — размер карты теней
};

Texture2D    gAlbedo : register(t0);
Texture2D    gNormal : register(t1);
Texture2D    gOrm    : register(t2);   // R — AO, G — roughness, B — metallic
Texture2D    gShadow : register(t3);

SamplerState gAniso  : register(s0);
SamplerState gShadowS : register(s1);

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

PSInput VSPbr(VSInput input)
{
    PSInput output;
    float4 world = mul(gModel, float4(input.position, 1.0));
    output.worldPos = world.xyz;
    // Модельные матрицы сцены — перенос и поворот без масштаба, поэтому для
    // нормалей годится верхняя 3x3 как есть.
    output.normal = mul((float3x3)gModel, input.normal);
    output.texCoord = input.texCoord;
    output.position = mul(gViewProj, world);
    return output;
}

static const float PI = 3.14159265;

float3 fresnelSchlick(float cosTheta, float3 f0)
{
    return f0 + (1.0 - f0) * pow(saturate(1.0 - cosTheta), 5.0);
}

// Микрораспределение нормалей GGX: какую долю микрограней разворачивает
// ровно к полувектору. Отсюда блик и его ширина от шероховатости.
float distributionGGX(float nDotH, float roughness)
{
    float a  = roughness * roughness;
    float a2 = a * a;
    float d  = nDotH * nDotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

// Затенение Смита: микрограни заслоняют друг друга.
float geometrySmith(float nDotV, float nDotL, float roughness)
{
    float r = roughness + 1.0;
    float k = (r * r) / 8.0;
    float gv = nDotV / (nDotV * (1.0 - k) + k);
    float gl = nDotL / (nDotL * (1.0 - k) + k);
    return gv * gl;
}

// Тень от солнца: сравнение глубины из карты теней с глубиной фрагмента.
//
// Четыре отсчёта по квадрату — дешёвый PCF: край тени получается мягким, а
// не пилообразным.
float sampleShadow(float3 worldPos, float nDotL)
{
    float4 lightSpace = mul(gLightViewProj, float4(worldPos, 1.0));
    float3 projected = lightSpace.xyz / lightSpace.w;
    float2 uv = float2(projected.x * 0.5 + 0.5, 0.5 - projected.y * 0.5);
    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
        return 1.0;

    // Смещение растёт с наклоном поверхности: на скользящем свете одна и та
    // же глубина покрывает больше мировых единиц, и без этого по граням
    // кубика ползёт «акне».
    float bias = max(0.0016 * (1.0 - nDotL), 0.0002);
    float2 texel = 1.0 / max(gParams.y, 1.0);

    static const float2 offsets[4] = {
        float2(-0.7, -0.7), float2(0.7, -0.7),
        float2(-0.7,  0.7), float2(0.7,  0.7)
    };
    float sum = 0.0;
    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        float depth = gShadow.SampleLevel(gShadowS, uv + offsets[i] * texel, 0).r;
        sum += (projected.z - bias <= depth) ? 1.0 : 0.0;
    }
    return sum * 0.25;
}

float4 PSPbr(PSInput input) : SV_TARGET
{
    // Albedo создан в формате sRGB: видеокарта уже перевела его в линейное
    // пространство при выборке. Карты нормалей и ORM — обычные числа.
    float3 albedo    = gAlbedo.Sample(gAniso, input.texCoord).rgb;
    float3 tangentN  = gNormal.Sample(gAniso, input.texCoord).xyz * 2.0 - 1.0;
    float4 orm       = gOrm.Sample(gAniso, input.texCoord);
    float  ao        = orm.r;
    float  roughness = clamp(orm.g, 0.04, 1.0);
    float  metallic  = orm.b;

    float3 ng = normalize(input.normal);

    // Тангент-базис достраивается по производным: tangent в вершинах не
    // хранится, а карте нормалей он нужен. Для планарных UV на гранях
    // коробки производные постоянны, так что результат точный.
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

    float3 v = normalize(gCameraPos.xyz - input.worldPos);
    float3 l = normalize(gLightDir.xyz);
    float3 h = normalize(v + l);

    float nDotL = saturate(dot(n, l));
    float nDotV = saturate(dot(n, v)) + 1e-4;
    float nDotH = saturate(dot(n, h));
    float vDotH = saturate(dot(v, h));

    // Диэлектрик отражает 4 % (F0 = 0.04), металл — свой цвет из albedo.
    float3 f0 = lerp(float3(0.04, 0.04, 0.04), albedo, metallic);
    float3 f  = fresnelSchlick(vDotH, f0);
    float  d  = distributionGGX(nDotH, roughness);
    float  g  = geometrySmith(nDotV, nDotL, roughness);
    float3 specular = (d * g * f) / max(4.0 * nDotV * nDotL, 1e-4);
    float3 kd = (1.0 - f) * (1.0 - metallic);

    float shadow = sampleShadow(input.worldPos, nDotL);
    float3 direct = (kd * albedo / PI + specular) * gLightColor.rgb * (nDotL * shadow);

    // Рассеянный свет — полусфера: сверху цвет неба, снизу отражённый от
    // пола. Без него дерево в тени становится плоским пятном.
    float hemi = ng.y * 0.5 + 0.5;
    float3 ambient = lerp(gGroundColor.rgb, gSkyColor.rgb, hemi) * albedo * ao;

    float3 color = direct + ambient;
    // Тональная компрессия по Райнхарду: яркость гасится плавно, а не
    // срезается на единице, поэтому блики на камне не выбиваются в белый,
    // а сохраняют форму.
    float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
    color *= (luma / (1.0 + luma)) / max(luma, 1e-4);
    return float4(pow(color, float3(1.0 / 2.2, 1.0 / 2.2, 1.0 / 2.2)), 1.0);
}