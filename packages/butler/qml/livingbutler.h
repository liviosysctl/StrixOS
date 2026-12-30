// The butler as an item of QML: he lives in the Rust of ../core, and what he looks like at a moment comes here as a
// picture. He has no clock of his own: whoever shows him calls tick(), and he draws nothing in between.
#pragma once

#include <QColor>
#include <QImage>
#include <QQuickItem>

struct Face;

class LivingButler : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QColor ink MEMBER m_ink NOTIFY coloursChanged)
    Q_PROPERTY(QColor accent MEMBER m_accent NOTIFY coloursChanged)
    Q_PROPERTY(QColor alert MEMBER m_alert NOTIFY coloursChanged)
    /// He comes out of gold dust when he is made
    Q_PROPERTY(bool arrives MEMBER m_arrives)
    /// He does things of his own while nothing goes on
    Q_PROPERTY(bool lives READ lives WRITE setLives NOTIFY livesChanged)
    /// How much goes on: 0 nothing moves, 1 he breathes, 2 he does something
    Q_PROPERTY(int pace READ pace NOTIFY paceChanged)

public:
    explicit LivingButler(QQuickItem *parent = nullptr);
    ~LivingButler() override;

    /// One line, as they go to the small display on the desk: "mood tea", "bring letter 2", "band gold"
    Q_INVOKABLE bool tell(const QString &line);
    /// So many seconds later, and he is drawn anew
    Q_INVOKABLE void tick(qreal seconds);
    /// A press at this place of the item
    Q_INVOKABLE void tap(qreal x, qreal y);

    bool lives() const { return m_lives; }
    void setLives(bool lives);
    int pace() const { return m_pace; }

Q_SIGNALS:
    void coloursChanged();
    void livesChanged();
    void paceChanged();
    /// A press has shown what was new
    void saw();

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void itemChange(ItemChange change, const ItemChangeData &data) override;
    QSGNode *updatePaintNode(QSGNode *node, UpdatePaintNodeData *) override;

private:
    void fit();
    void colour();
    void look();

    Face *m_face = nullptr;
    QSize m_size;
    QImage m_image;
    QColor m_ink = QColor(0xf3, 0xe9, 0xdf);
    QColor m_accent = QColor(0xc1, 0x9f, 0x66);
    QColor m_alert = QColor(0xc4, 0x3a, 0x24);
    bool m_arrives = false;
    bool m_lives = true;
    int m_pace = 2;
};
