-- =============================================================
-- 智能图书馆管理系统 · 数据库设计（阶段性草案）
-- 目标数据库：SeekDB（兼容 MySQL 协议）；如使用 MySQL 8.0，
--   VECTOR(512) 改为 BLOB/JSON，向量检索改由 pyseekdb Collection 完成。
-- =============================================================
CREATE DATABASE IF NOT EXISTS smart_library
  DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;
USE smart_library;

-- 1. 用户表
CREATE TABLE IF NOT EXISTS users (
  user_id       BIGINT       NOT NULL AUTO_INCREMENT COMMENT '用户编号',
  card_no       VARCHAR(20)  NOT NULL COMMENT '借书证号',
  name          VARCHAR(50)  NOT NULL COMMENT '姓名',
  password_hash VARCHAR(100) NOT NULL COMMENT '密码哈希（bcrypt）',
  role          ENUM('reader','librarian') NOT NULL DEFAULT 'reader' COMMENT '角色',
  phone         VARCHAR(20)  DEFAULT NULL COMMENT '联系电话',
  email         VARCHAR(100) DEFAULT NULL COMMENT '邮箱',
  status        ENUM('active','frozen') NOT NULL DEFAULT 'active' COMMENT '账号状态',
  created_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  PRIMARY KEY (user_id),
  UNIQUE KEY uk_users_card_no (card_no),
  KEY idx_users_role_status (role, status)
) ENGINE=InnoDB COMMENT='用户表';

-- 2. 分类表（支持多级）
CREATE TABLE IF NOT EXISTS categories (
  category_id BIGINT      NOT NULL AUTO_INCREMENT COMMENT '分类编号',
  name        VARCHAR(50) NOT NULL COMMENT '分类名称',
  parent_id   BIGINT      DEFAULT NULL COMMENT '上级分类，NULL 为顶级',
  sort_no     INT         NOT NULL DEFAULT 0 COMMENT '排序号',
  PRIMARY KEY (category_id),
  UNIQUE KEY uk_categories_name (name),
  KEY idx_categories_parent (parent_id),
  CONSTRAINT fk_categories_parent FOREIGN KEY (parent_id)
    REFERENCES categories (category_id) ON DELETE RESTRICT
) ENGINE=InnoDB COMMENT='图书分类表';

-- 3. 图书表（书目 + 库存）
CREATE TABLE IF NOT EXISTS books (
  book_id          BIGINT       NOT NULL AUTO_INCREMENT COMMENT '图书编号',
  isbn             VARCHAR(20)  NOT NULL COMMENT 'ISBN',
  title            VARCHAR(200) NOT NULL COMMENT '书名',
  author           VARCHAR(100) NOT NULL COMMENT '作者',
  publisher        VARCHAR(100) DEFAULT NULL COMMENT '出版社',
  category_id      BIGINT       NOT NULL COMMENT '分类',
  publish_date     DATE         DEFAULT NULL COMMENT '出版日期',
  price            DECIMAL(8,2) DEFAULT NULL COMMENT '价格',
  summary          TEXT         COMMENT '内容简介',
  location         VARCHAR(50)  DEFAULT NULL COMMENT '馆藏位置（书架号）',
  total_copies     INT          NOT NULL DEFAULT 1 COMMENT '总册数',
  available_copies INT          NOT NULL DEFAULT 0 COMMENT '可借册数',
  status           ENUM('on_shelf','off_shelf') NOT NULL DEFAULT 'on_shelf' COMMENT '上架状态',
  created_at       DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  PRIMARY KEY (book_id),
  UNIQUE KEY uk_books_isbn (isbn),
  KEY idx_books_category (category_id),
  KEY idx_books_title (title),
  KEY idx_books_status_avail (status, available_copies),
  CONSTRAINT fk_books_category FOREIGN KEY (category_id)
    REFERENCES categories (category_id) ON DELETE RESTRICT,
  CONSTRAINT ck_books_copies CHECK (total_copies >= 0
    AND available_copies >= 0 AND available_copies <= total_copies)
) ENGINE=InnoDB COMMENT='图书表';

-- 4. 借阅记录表
CREATE TABLE IF NOT EXISTS borrow_records (
  record_id    BIGINT       NOT NULL AUTO_INCREMENT COMMENT '借阅流水号',
  user_id      BIGINT       NOT NULL COMMENT '借阅人',
  book_id      BIGINT       NOT NULL COMMENT '图书',
  borrow_date  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '借出日期',
  due_date     DATETIME     NOT NULL COMMENT '应还日期',
  return_date  DATETIME     DEFAULT NULL COMMENT '归还日期',
  renew_count  TINYINT      NOT NULL DEFAULT 0 COMMENT '续借次数',
  status       ENUM('pending','borrowed','returned','overdue','lost')
               NOT NULL DEFAULT 'pending' COMMENT '借阅状态',
  fine_amount  DECIMAL(8,2) NOT NULL DEFAULT 0 COMMENT '赔偿金额',
  operator_id  BIGINT       DEFAULT NULL COMMENT '经办馆员',
  remark       VARCHAR(255) DEFAULT NULL COMMENT '备注',
  PRIMARY KEY (record_id),
  KEY idx_br_user_status (user_id, status),
  KEY idx_br_book_status (book_id, status),
  KEY idx_br_due_date (due_date),
  CONSTRAINT fk_br_user FOREIGN KEY (user_id)
    REFERENCES users (user_id) ON DELETE RESTRICT,
  CONSTRAINT fk_br_book FOREIGN KEY (book_id)
    REFERENCES books (book_id) ON DELETE RESTRICT,
  CONSTRAINT fk_br_operator FOREIGN KEY (operator_id)
    REFERENCES users (user_id) ON DELETE RESTRICT,
  CONSTRAINT ck_br_fine CHECK (fine_amount >= 0)
) ENGINE=InnoDB COMMENT='借阅记录表';

-- 5. 预约表
CREATE TABLE IF NOT EXISTS reservations (
  reservation_id BIGINT   NOT NULL AUTO_INCREMENT COMMENT '预约编号',
  user_id        BIGINT   NOT NULL COMMENT '预约人',
  book_id        BIGINT   NOT NULL COMMENT '图书',
  reserve_time   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '预约时间',
  status         ENUM('waiting','ready','cancelled','expired')
                 NOT NULL DEFAULT 'waiting' COMMENT '预约状态',
  PRIMARY KEY (reservation_id),
  KEY idx_rsv_book_status (book_id, status),
  KEY idx_rsv_user_status (user_id, status),
  CONSTRAINT fk_rsv_user FOREIGN KEY (user_id)
    REFERENCES users (user_id) ON DELETE RESTRICT,
  CONSTRAINT fk_rsv_book FOREIGN KEY (book_id)
    REFERENCES books (book_id) ON DELETE RESTRICT
) ENGINE=InnoDB COMMENT='预约表';

-- 6. 图书向量表（SeekDB 向量列；HNSW 索引语法以 SeekDB 手册为准）
CREATE TABLE IF NOT EXISTS book_vectors (
  vector_id  BIGINT      NOT NULL AUTO_INCREMENT COMMENT '向量记录编号',
  book_id    BIGINT      NOT NULL COMMENT '对应图书',
  chunk_text TEXT        NOT NULL COMMENT '参与向量化的文本块',
  embedding  VECTOR(512) NOT NULL COMMENT '文本向量',
  model      VARCHAR(64) DEFAULT NULL COMMENT 'Embedding 模型名称',
  updated_at DATETIME    NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (vector_id),
  UNIQUE KEY uk_bv_book (book_id),
  CONSTRAINT fk_bv_book FOREIGN KEY (book_id)
    REFERENCES books (book_id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='图书向量表';

-- -------------------------------------------------------------
-- 示例数据（演示用，正式数据由馆员录入）
INSERT INTO users (card_no, name, password_hash, role, status)
VALUES ('R2026001', '张仕钰', '<bcrypt-hash>', 'reader', 'active'),
       ('L2026001', '贾梓扬', '<bcrypt-hash>', 'librarian', 'active');

INSERT INTO categories (name, parent_id, sort_no) VALUES ('计算机', NULL, 1);
INSERT INTO books (isbn, title, author, category_id, summary, location,
                   total_copies, available_copies, status)
VALUES ('9787111558422', '数据库系统概念（原书第7版）', 'Abraham Silberschatz',
        1, '数据库系统经典教材，讲解事务、并发控制与恢复等内容。', 'A-03-12',
        3, 2, 'on_shelf');

-- -------------------------------------------------------------
-- 常用业务查询示例
-- (1) 分类借阅量统计（多表 JOIN + 聚合统计）
SELECT c.name AS category, COUNT(*) AS borrow_cnt
FROM borrow_records br
JOIN books b ON b.book_id = br.book_id
JOIN categories c ON c.category_id = b.category_id
WHERE br.borrow_date >= '2026-09-01'
GROUP BY c.name
ORDER BY borrow_cnt DESC;

-- (2) 图书借阅排行 Top10
SELECT b.title, COUNT(*) AS cnt
FROM borrow_records br JOIN books b ON b.book_id = br.book_id
GROUP BY b.book_id, b.title
ORDER BY cnt DESC
LIMIT 10;

-- (3) 当前逾期清单
SELECT br.record_id, u.name AS reader, b.title,
       br.due_date, DATEDIFF(CURDATE(), br.due_date) AS overdue_days
FROM borrow_records br
JOIN users u ON u.user_id = br.user_id
JOIN books b ON b.book_id = br.book_id
WHERE br.status = 'borrowed' AND br.due_date < NOW()
ORDER BY br.due_date;

-- (4) 语义检索（向量相似度 Top-K，函数名以 SeekDB 手册为准）
SELECT b.book_id, b.title, b.author, b.category_id,
       b.available_copies, b.location
FROM book_vectors v JOIN books b ON b.book_id = v.book_id
WHERE b.status = 'on_shelf'
ORDER BY cosine_distance(v.embedding, :query_vec) ASC
LIMIT 20;

-- (5) 借出事务：条件扣减库存 + 写入借阅记录（失败回滚）
START TRANSACTION;
UPDATE books
   SET available_copies = available_copies - 1
 WHERE book_id = 1 AND available_copies > 0 AND status = 'on_shelf';
-- 应用层校验影响行数 = 1，否则 ROLLBACK
INSERT INTO borrow_records (user_id, book_id, borrow_date, due_date, status)
VALUES (1, 1, NOW(), DATE_ADD(NOW(), INTERVAL 30 DAY), 'borrowed');
COMMIT;

-- (6) 归还事务：恢复库存 + 结算逾期 + 触发预约转换
START TRANSACTION;
UPDATE borrow_records
   SET return_date = NOW(), status = 'returned'
 WHERE record_id = 1 AND status IN ('borrowed','overdue');
UPDATE books
   SET available_copies = available_copies + 1
 WHERE book_id = 1;
UPDATE reservations
   SET status = 'ready'
 WHERE book_id = 1 AND status = 'waiting'
 ORDER BY reserve_time
 LIMIT 1;
COMMIT;
