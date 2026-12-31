-- Staging only. Dedicated empty database, run once as schema owner.
BEGIN;
CREATE SCHEMA shop;
SET LOCAL search_path = shop, pg_catalog;
CREATE TABLE admins (uid bigint PRIMARY KEY);
CREATE TABLE product (id serial PRIMARY KEY, name text UNIQUE NOT NULL, price int NOT NULL CHECK(price>0), description text NOT NULL);
CREATE TABLE orders (id bigserial PRIMARY KEY, uid bigint NOT NULL, pid int REFERENCES product NOT NULL, qty int NOT NULL CHECK(qty BETWEEN 1 AND 10), total bigint NOT NULL, expires timestamptz NOT NULL DEFAULT now()+interval '10 minutes', status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','cancelled','expired','paid','sent')), lease timestamptz, attempts int NOT NULL DEFAULT 0);
CREATE UNIQUE INDEX one_pending ON orders(uid) WHERE status='pending';
CREATE TABLE stock (code text PRIMARY KEY CHECK(code ~ '^DEMO-[A-Z0-9-]{1,40}$'), pid int REFERENCES product NOT NULL, oid bigint REFERENCES orders, disabled boolean NOT NULL DEFAULT false);
CREATE INDEX available ON stock(pid) WHERE oid IS NULL AND NOT disabled;
CREATE TABLE session (uid bigint PRIMARY KEY, pid int REFERENCES product NOT NULL);
CREATE TABLE seen (event bigint PRIMARY KEY);
INSERT INTO product(name,price,description) VALUES ('Key thử',5000,'Một mã DEMO cho mỗi sản phẩm.');
INSERT INTO stock VALUES ('DEMO-A',1),('DEMO-B',1),('DEMO-C',1);
CREATE FUNCTION sweep() RETURNS int LANGUAGE plpgsql SET search_path=shop,pg_catalog AS $$
DECLARE n int;
BEGIN
 PERFORM pg_advisory_xact_lock(731123);
 WITH expired AS (UPDATE orders SET status='expired' WHERE status='pending' AND expires<=clock_timestamp() RETURNING id)
 UPDATE stock SET oid=NULL WHERE oid IN (SELECT id FROM expired);
 GET DIAGNOSTICS n=ROW_COUNT;
 RETURN n;
END $$;
CREATE FUNCTION handle(e bigint,u bigint,t text) RETURNS jsonb LANGUAGE plpgsql SET search_path=shop,pg_catalog AS $$
DECLARE msg text; buttons jsonb='[]'; p product; o orders; q int; n int; v text[]; payload text; cmd text; a boolean;
BEGIN
 PERFORM sweep();
 INSERT INTO seen VALUES(e) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT EXISTS(SELECT FROM admins WHERE uid=u) INTO a;
 cmd:=split_part(t,' ',1);
 IF cmd IN ('/shop','/start') THEN
   DELETE FROM session WHERE uid=u;
   SELECT coalesce(jsonb_agg(jsonb_build_array(name||' · '||price||'đ · còn '||(SELECT count(*) FROM stock WHERE pid=p1.id AND oid IS NULL AND NOT disabled),'item '||id) ORDER BY id),'[]') INTO buttons FROM product p1;
   msg:='Chọn sản phẩm';
 ELSIF t ~ '^(item|buy) [0-9]{1,9}$' THEN
   SELECT * INTO p FROM product WHERE id=split_part(t,' ',2)::int;
   IF FOUND AND cmd='item' THEN
     msg:=p.name||E'\n'||p.description||E'\nĐơn giá '||p.price||'đ';
     buttons:=jsonb_build_array(jsonb_build_array('Mua ngay','buy '||p.id));
   ELSIF FOUND THEN
     INSERT INTO session VALUES(u,p.id) ON CONFLICT(uid) DO UPDATE SET pid=excluded.pid;
     msg:='Số lượng muốn mua (1–10)?';
   END IF;
 ELSIF t ~ '^[0-9]{1,2}$' THEN
   SELECT pr.* INTO p FROM product pr JOIN session s ON s.pid=pr.id WHERE s.uid=u;
   q:=t::int;
   IF p.id IS NULL THEN msg:='Chọn sản phẩm từ /shop trước.';
   ELSIF EXISTS(SELECT FROM orders WHERE uid=u AND status='pending') THEN msg:='Bạn có đơn đang chờ. Xem /history để hủy.';
   ELSIF q NOT BETWEEN 1 AND 10 THEN msg:='Nhập số nguyên từ 1 đến 10.';
   ELSIF q>(SELECT count(*) FROM stock WHERE pid=p.id AND oid IS NULL AND NOT disabled) THEN msg:='Không đủ hàng. Chọn số lượng nhỏ hơn.';
   ELSE
     INSERT INTO orders(uid,pid,qty,total) VALUES(u,p.id,q,q::bigint*p.price) RETURNING * INTO o;
     UPDATE stock SET oid=o.id WHERE code IN (SELECT code FROM stock WHERE pid=p.id AND oid IS NULL AND NOT disabled ORDER BY code LIMIT q);
     DELETE FROM session WHERE uid=u;
     msg:=format('Đơn thử #%s · %s × %s · %sđ. Giữ hàng 10 phút. Nội dung DEMO-%s. Hủy bằng /cancel %s.',o.id,q,p.name,o.total,o.id,o.id);
     payload:=format('DEMO ONLY / ORDER %s / VND %s / REF DEMO-%s',o.id,o.total,o.id);
   END IF;
 ELSIF t ~ '^/cancel [0-9]{1,18}$' THEN
   UPDATE orders SET status='cancelled' WHERE id=split_part(t,' ',2)::bigint AND uid=u AND status='pending' RETURNING * INTO o;
   IF FOUND THEN UPDATE stock SET oid=NULL WHERE oid=o.id; msg:='Đã hủy và trả hàng về kho.';
   ELSE msg:='Đơn không thể hủy.'; END IF;
 ELSIF cmd='/history' THEN
   SELECT string_agg(format('#%s · %sđ · %s',id,total,status),E'\n' ORDER BY id DESC) INTO msg FROM (SELECT * FROM orders WHERE uid=u ORDER BY id DESC LIMIT 10) h;
   msg:=coalesce(msg,'Chưa có đơn.')||E'\nHủy đơn đang chờ bằng /cancel ID.';
 ELSIF a AND cmd='/admin' THEN msg:=E'/stock\n/product Tên | Giá VND | Mô tả\n/import ID rồi xuống dòng, mỗi dòng một mã DEMO-...\n/disable DEMO-...\n/pay ID để giả lập đã thu tiền';
 ELSIF a AND cmd='/product' THEN
   v:=regexp_split_to_array(substr(t,10),' *[|] *');
   IF cardinality(v)=3 AND length(v[1]) BETWEEN 1 AND 48 AND v[2] ~ '^[1-9][0-9]{0,8}$' AND length(v[3]) BETWEEN 1 AND 400 AND (EXISTS(SELECT FROM product WHERE name=v[1]) OR (SELECT count(*) FROM product)<30) THEN
     INSERT INTO product(name,price,description) VALUES(v[1],v[2]::int,v[3]) ON CONFLICT(name) DO UPDATE SET price=excluded.price,description=excluded.description RETURNING * INTO p;
     msg:='Đã lưu sản phẩm #'||p.id;
   ELSE msg:='Kiểm tra định dạng. Tối đa 30 sản phẩm.'; END IF;
 ELSIF a AND t ~ '^/import [0-9]{1,9}\n' THEN
   v:=string_to_array(replace(t,chr(13),''),chr(10)); q:=split_part(v[1],' ',2)::int;
   IF EXISTS(SELECT FROM product WHERE id=q) AND cardinality(v)<=101 AND NOT EXISTS(SELECT FROM unnest(v[2:]) k WHERE k !~ '^DEMO-[A-Z0-9-]{1,40}$') THEN
     INSERT INTO stock(code,pid) SELECT k,q FROM unnest(v[2:]) k ON CONFLICT DO NOTHING;
     GET DIAGNOSTICS n=ROW_COUNT; msg:=format('Thêm %s, trùng %s.',n,cardinality(v)-1-n);
   ELSE msg:='Sai ID, mã hoặc số dòng (tối đa 100).'; END IF;
 ELSIF a AND cmd='/disable' THEN
   UPDATE stock SET disabled=true WHERE code=split_part(t,' ',2) AND oid IS NULL AND NOT disabled;
   msg:=CASE WHEN FOUND THEN 'Đã ngừng bán mã.' ELSE 'Mã không khả dụng.' END;
 ELSIF a AND cmd='/stock' THEN
   SELECT string_agg(format('#%s %s · còn %s / giữ %s / bán %s / khóa %s',id,name,free,held,sold,off),E'\n' ORDER BY id) INTO msg FROM
   (SELECT pr.id,pr.name,count(s.code) FILTER(WHERE s.oid IS NULL AND NOT s.disabled) free,count(*) FILTER(WHERE o1.status='pending') held,count(*) FILTER(WHERE o1.status IN ('paid','sent')) sold,count(*) FILTER(WHERE s.disabled) off FROM product pr LEFT JOIN stock s ON s.pid=pr.id LEFT JOIN orders o1 ON o1.id=s.oid GROUP BY pr.id) z;
 ELSIF a AND t ~ '^/pay [0-9]{1,18}$' THEN
   UPDATE orders SET status='paid' WHERE id=split_part(t,' ',2)::bigint AND status='pending' AND expires>clock_timestamp();
   msg:=CASE WHEN FOUND THEN 'Đã ghi nhận thanh toán thử.' ELSE 'Không có đơn đang chờ hợp lệ.' END;
 END IF;
 RETURN jsonb_build_object('uid',u::text,'text',coalesce(msg,'Dùng /shop hoặc /history.'),'buttons',buttons,'qr',payload);
END $$;
CREATE FUNCTION claim() RETURNS TABLE(id bigint,uid bigint,body text,attempt int) LANGUAGE sql SET search_path=shop,pg_catalog AS $$
 WITH pick AS (SELECT o.id FROM orders o WHERE status='paid' AND attempts<5 AND (lease IS NULL OR lease<now()) ORDER BY o.id LIMIT 1 FOR UPDATE SKIP LOCKED),
 got AS (UPDATE orders o SET lease=now()+interval '2 minutes',attempts=attempts+1 FROM pick WHERE pick.id=o.id RETURNING o.*)
 SELECT g.id,g.uid,format('Đơn #%s. Mã thử của bạn:%s%s',g.id,chr(10),string_agg(s.code,chr(10) ORDER BY s.code)),g.attempts FROM got g JOIN stock s ON s.oid=g.id GROUP BY g.id,g.uid,g.attempts;
$$;
COMMIT;
