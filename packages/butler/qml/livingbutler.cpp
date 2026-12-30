#include "livingbutler.h"

#include <QQuickWindow>
#include <QSGSimpleTextureNode>

extern "C" {
Face *butler_new(size_t width, size_t height, bool arrives);
void butler_free(Face *face);
void butler_size(Face *face, size_t width, size_t height);
void butler_colours(Face *face, uint32_t ink, uint32_t accent, uint32_t alert);
bool butler_tell(Face *face, const uint8_t *line, size_t length);
void butler_tick(Face *face, float seconds);
bool butler_paint(Face *face, uint32_t *out, size_t length);
bool butler_saw(Face *face);
void butler_lives(Face *face, bool lives);
int32_t butler_pace(Face *face);
}

LivingButler::LivingButler(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    connect(this, &LivingButler::coloursChanged, this, &LivingButler::colour);
}

LivingButler::~LivingButler()
{
    butler_free(m_face);
}

void LivingButler::componentComplete()
{
    QQuickItem::componentComplete();
    fit();
}

void LivingButler::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickItem::geometryChange(now, before);
    if (now.size() != before.size())
        fit();
}

void LivingButler::itemChange(ItemChange change, const ItemChangeData &data)
{
    QQuickItem::itemChange(change, data);
    if (change == ItemDevicePixelRatioHasChanged || change == ItemSceneChange)
        fit();
}

// As many pixels as the screen has for him. He is made with the first size that is one, and keeps what he does when it
// changes
void LivingButler::fit()
{
    if (!isComponentComplete())
        return;
    const qreal ratio = window() ? window()->effectiveDevicePixelRatio() : 1.0;
    const QSize size(qRound(width() * ratio), qRound(height() * ratio));
    if (size.isEmpty() || size == m_size)
        return;
    m_size = size.boundedTo(QSize(4096, 4096));
    if (m_face) {
        butler_size(m_face, m_size.width(), m_size.height());
    } else {
        m_face = butler_new(m_size.width(), m_size.height(), m_arrives);
        if (m_face)
            butler_lives(m_face, m_lives);
        colour();
    }
    update();
}

void LivingButler::setLives(bool lives)
{
    if (lives == m_lives)
        return;
    m_lives = lives;
    if (m_face)
        butler_lives(m_face, lives);
    Q_EMIT livesChanged();
}

// How much goes on may be something else now
void LivingButler::look()
{
    const int pace = m_face ? butler_pace(m_face) : 0;
    if (pace == m_pace)
        return;
    m_pace = pace;
    Q_EMIT paceChanged();
}

void LivingButler::colour()
{
    if (m_face)
        butler_colours(m_face, m_ink.rgb() & 0xffffff, m_accent.rgb() & 0xffffff, m_alert.rgb() & 0xffffff);
    update();
}

bool LivingButler::tell(const QString &line)
{
    const QByteArray bytes = line.toUtf8();
    const bool understood = m_face && butler_tell(m_face, reinterpret_cast<const uint8_t *>(bytes.constData()), bytes.size());
    look();
    return understood;
}

void LivingButler::tick(qreal seconds)
{
    if (!m_face)
        return;
    butler_tick(m_face, float(seconds));
    if (butler_saw(m_face))
        Q_EMIT saw();
    look();
    update();
}

void LivingButler::tap(qreal x, qreal y)
{
    if (width() <= 0 || height() <= 0)
        return;
    tell(QStringLiteral("tap %1 %2").arg(x * m_size.width() / width()).arg(y * m_size.height() / height()));
}

// Called while the thread of the window stands still, so nobody else is with him
QSGNode *LivingButler::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<QSGSimpleTextureNode *>(old);
    if (!m_face || m_size.isEmpty() || !window()) {
        delete node;
        return nullptr;
    }
    if (m_image.size() != m_size)
        m_image = QImage(m_size, QImage::Format_ARGB32_Premultiplied);
    if (!butler_paint(m_face, reinterpret_cast<uint32_t *>(m_image.bits()), size_t(m_size.width()) * m_size.height())) {
        delete node;
        return nullptr;
    }
    if (!node) {
        node = new QSGSimpleTextureNode;
        node->setOwnsTexture(true);
        node->setFiltering(QSGTexture::Linear);
    }
    // The node lets go of the texture before
    node->setTexture(window()->createTextureFromImage(m_image, QQuickWindow::TextureHasAlphaChannel));
    node->setRect(boundingRect());
    return node;
}
