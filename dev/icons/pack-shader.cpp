// Packs one shader for Qt Quick's ShaderEffect, without qt6-shadertools.
//
//   pack-shader SHADER.frag|SHADER.vert SHADER.spv OUT.qsb
//
// Qt loads shaders only from a .qsb: the same shader once per graphics API,
// with a table of its uniforms. Qt's own `qsb` makes one from the .frag. This
// makes the same container from the .frag and its SPIR-V (glslangValidator)
// for the two APIs Qt Quick has on Linux, OpenGL and Vulkan. It reads the
// subset our shaders are written in: one std140 block named `ubuf` at binding
// 0, samplers from binding 1 up, and vec2 or vec4 inputs and outputs. The same
// packer as dev/shaders/pack-shader.cpp, which reads fragment shaders only.
#include <QByteArray>
#include <QFile>
#include <QRegularExpression>
#include <QTextStream>
#include <private/qshaderdescription_p.h>
#include <rhi/qshader.h>

using Desc = QShaderDescription;

static int fail(const QString& why) {
    QTextStream(stderr) << "pack-shader: " << why << Qt::endl;
    return 1;
}

int main(int argc, char** argv) {
    if (argc != 4)
        return fail("usage: pack-shader SHADER.frag SHADER.spv OUT.qsb");
    QFile source(argv[1]), spirv(argv[2]), out(argv[3]);
    if (!source.open(QIODevice::ReadOnly) || !spirv.open(QIODevice::ReadOnly))
        return fail("cannot read the shader");
    QString text = QString::fromUtf8(source.readAll());

    // Name, bytes and alignment of the std140 types a ShaderEffect property fills.
    struct Type { const char* name; Desc::VariableType type; int size, align; };
    const Type types[] = {{"float", Desc::Float, 4, 4}, {"vec2", Desc::Vec2, 8, 8}, {"vec4", Desc::Vec4, 16, 16}, {"mat4", Desc::Mat4, 64, 16}};

    static const QRegularExpression blockAt(R"(layout\(std140,\s*binding\s*=\s*0\)\s*uniform\s+buf\s*\{([^}]*)\}\s*ubuf\s*;)");
    const auto block = blockAt.match(text);
    if (!block.hasMatch())
        return fail("no std140 block `uniform buf { ... } ubuf;` at binding 0");
    QString body = block.captured(1);
    body.remove(QRegularExpression("//[^\n]*"));

    Desc::UniformBlock uniforms;
    uniforms.blockName = "buf";
    uniforms.structName = "ubuf";
    uniforms.binding = 0;
    uniforms.descriptorSet = 0;
    int offset = 0;
    for (const QString& line : body.split(';', Qt::SkipEmptyParts)) {
        const QStringList words = line.simplified().split(' ', Qt::SkipEmptyParts);
        if (words.isEmpty())
            continue;
        const Type* type = nullptr;
        for (const Type& candidate : types)
            if (words.size() == 2 && words[0] == candidate.name)
                type = &candidate;
        if (!type)
            return fail("not one float, vec2, vec4 or mat4 per line: " + line.simplified());
        offset = (offset + type->align - 1) / type->align * type->align;
        Desc::BlockVariable member;
        member.name = words[1].toUtf8();
        member.type = type->type;
        member.offset = offset;
        member.size = type->size;
        if (type->type == Desc::Mat4)
            member.matrixStride = 16;
        uniforms.members.append(member);
        offset += type->size;
    }
    uniforms.size = (offset + 15) / 16 * 16;

    Desc description;
    auto* d = QShaderDescriptionPrivate::get(&description);
    d->uniformBlocks.append(uniforms);
    static const QRegularExpression samplerAt(R"(layout\(binding\s*=\s*(\d+)\)\s*uniform\s+sampler2D\s+(\w+)\s*;)");
    for (auto it = samplerAt.globalMatch(text); it.hasNext();) {
        const auto match = it.next();
        Desc::InOutVariable sampler;
        sampler.name = match.captured(2).toUtf8();
        sampler.type = Desc::Sampler2D;
        sampler.binding = match.captured(1).toInt();
        sampler.descriptorSet = 0;
        d->combinedImageSamplers.append(sampler);
    }
    const bool vertex = QString(argv[1]).endsWith(".vert");
    static const QRegularExpression throughAt(R"(layout\(location\s*=\s*(\d+)\)\s*(flat\s+)?(in|out)\s+(vec2|vec4)\s+(\w+)\s*;)");
    for (auto it = throughAt.globalMatch(text); it.hasNext();) {
        const auto match = it.next();
        Desc::InOutVariable variable;
        variable.name = match.captured(5).toUtf8();
        variable.type = match.captured(4) == "vec2" ? Desc::Vec2 : Desc::Vec4;
        variable.location = match.captured(1).toInt();
        (match.captured(3) == "in" ? d->inVars : d->outVars).append(variable);
    }

    // OpenGL has no uniform blocks in Qt: the block becomes a plain struct of
    // the same name, and the layout qualifiers go.
    text.replace(blockAt, "struct buf {\\1};\nuniform buf ubuf;");
    text.replace(samplerAt, "uniform sampler2D \\2;");
    // Vertex inputs and the fragment's output keep their places; what goes
    // between the two is matched by name.
    text.replace(QRegularExpression(vertex ? R"(layout\(location\s*=\s*\d+\)\s*(?=(flat\s+)?out\s))" : R"(layout\(location\s*=\s*\d+\)\s*(?=(flat\s+)?in\s))"), "");
    text.remove(QRegularExpression(R"(^#version[^\n]*\n)", QRegularExpression::MultilineOption));

    QShader shader;
    shader.setStage(vertex ? QShader::VertexStage : QShader::FragmentStage);
    shader.setDescription(description);
    shader.setShader(QShaderKey(QShader::SpirvShader, QShaderVersion(100)), QShaderCode(spirv.readAll(), "main"));
    shader.setShader(QShaderKey(QShader::GlslShader, QShaderVersion(300, QShaderVersion::GlslEs)),
                     QShaderCode(("#version 300 es\nprecision highp float;\n" + text).toUtf8(), "main"));
    shader.setShader(QShaderKey(QShader::GlslShader, QShaderVersion(330)), QShaderCode(("#version 330\n" + text).toUtf8(), "main"));

    if (!out.open(QIODevice::WriteOnly))
        return fail("cannot write " + out.fileName());
    out.write(shader.serialized());
    // The offsets, for the build script to hold against glslang's own.
    for (const auto& member : uniforms.members)
        QTextStream(stdout) << member.name << ' ' << member.offset << '\n';
    return 0;
}
