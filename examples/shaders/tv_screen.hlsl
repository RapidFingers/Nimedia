// Что рисуется внутри телевизора: вращающийся текстурированный куб.
//
// Это отдельная сцена со своей камерой и своим блоком униформы, но набор
// карт тот же, что у прохода сцены: albedo, normal и ORM — материал кубика
// приходит из того же дерева, что и в PBR-примере.

cbuffer Globals : register(b0)
{
    float4x4 gViewProj;   // вид и проекция камеры внутри телевизора
    float4x4 gModel;      // поворот кубика
    float4   gEye;        // xyz — позиция камеры
    float4   gTint;       // rgb — цвет подсветки экрана, a — сила
};

Texture2D    gAlbedo : register(t0);
Texture2D    gNormal : register(t1);
Texture2D    gOrm    : register(t2);
SamplerState gAniso  : register(s0);

static const float PI = 3.14159265;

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

PSInput VSCube(VSInput input)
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
    float a  = roughness * roughness;
    float a2 = a * a;
    float d  = nDotH * nDotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float geometrySmith(float nDotV, float nDotL, float roughness)
{
    float r = roughness + 1.0;
    float k = (r * r) / 8.0;
    float gv = nDotV / (nDotV * (1.0 - k) + k);
    float gl = nDotL / (nDotL * (1.0 - k) + k);
    return gv * gl;
}

float4 PSCube(PSInput input) : SV_TARGET
{
    float3 albedo    = gAlbedo.Sample(gAniso, input.texCoord).rgb;
    float3 tangentN  = gNormal.Sample(gAniso, input.texCoord).xyz * 2.0 - 1.0;
    float4 orm       = gOrm.Sample(gAniso, input.texCoord);
    float  roughness = clamp(orm.g, 0.04, 1.0);
    float  metallic  = orm.b;
    float  ao        = orm.r;

    float3 ng = normalize(input.normal);

    // Тангент-базис по производным: тангенты в вершинах не хранятся.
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

    float3 v = normalize(gEye.xyz - input.worldPos);

    // Три источника, иначе куб выглядит плоской наклейкой: основной сверху-
    // слева, холодный контровой сзади-справа (он очерчивает силуэт) и слабая
    // подсветка от экрана снизу.
    float3 keyDir  = normalize(float3(-0.55, 0.72, 0.42));
    float3 rimDir  = normalize(float3(0.75, 0.35, -0.55));
    float3 fillDir = normalize(float3(0.25, -0.55, 0.60));

    float3 color = float3(0.0, 0.0, 0.0);
    [unroll]
    for (int i = 0; i < 3; ++i)
    {
        float3 l = i == 0 ? keyDir : (i == 1 ? rimDir : fillDir);
        float3 lightColor = i == 0 ? float3(3.1, 3.0, 2.85)
                          : i == 1 ? float3(1.15, 1.55, 2.1)
                                   : gTint.rgb * gTint.a * 0.55;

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
        color += (kd * albedo / PI + specular) * lightColor * nDotL;
    }

    // Рассеянный свет: сверху холодный, снизу — подсветка от экрана.
    float hemi = ng.y * 0.5 + 0.5;
    float3 ambient = lerp(gTint.rgb * gTint.a * 0.6, float3(0.28, 0.32, 0.42),
                          hemi) * albedo * ao;
    color += ambient;

    // Экран подсвечивает то, что на нём нарисовано. Добавка намеренно
    // слабая: сильная заливка превращает куб в белую наклейку — исчезают и
    // затенение граней, и фактура дерева.
    color += albedo * gTint.rgb * 0.35;

    // Компрессия и гамма: экран сам по себе светится, поэтому картинка
    // должна быть контрастной и не вязнуть в тёмных тонах.
    color = color / (color + 1.0);
    return float4(pow(color, float3(1.0 / 2.2, 1.0 / 2.2, 1.0 / 2.2)), 1.0);
}
