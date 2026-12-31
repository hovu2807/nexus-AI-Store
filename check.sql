-- Run on freshly seeded staging schema. No persistent changes.
BEGIN;
DO $$
DECLARE r jsonb; delivery record;
BEGIN
 INSERT INTO shop.admins VALUES(90001);
 PERFORM shop.handle(1,90002,'buy 1');
 r:=shop.handle(2,90002,'2');
 ASSERT r->>'qr' LIKE '%VND 10000%';
 ASSERT shop.handle(2,90002,'2') IS NULL;
 PERFORM shop.handle(3,90003,'buy 1');
 ASSERT shop.handle(4,90003,'2')->>'text' LIKE 'Không đủ%';
 ASSERT shop.handle(5,90003,'/pay 1')->>'text' LIKE 'Dùng%';
 ASSERT shop.handle(6,90003,'/cancel 1')->>'text' LIKE 'Đơn không%';
 ASSERT shop.handle(7,90001,'/pay 1')->>'text' LIKE 'Đã ghi%';
 ASSERT shop.handle(8,90001,'/pay 1')->>'text' LIKE 'Không có%';
 SELECT * INTO STRICT delivery FROM shop.claim();
 ASSERT delivery.uid=90002 AND delivery.body LIKE '%DEMO-A%DEMO-B%';
 ASSERT NOT EXISTS(SELECT FROM shop.claim());
 r:=shop.handle(9,90003,'1');
 UPDATE shop.orders SET expires=now()-interval '1 second' WHERE uid=90003;
 ASSERT shop.sweep()=1;
 ASSERT (SELECT count(*) FROM shop.stock WHERE oid IS NULL)=1;
 ASSERT shop.handle(10,90001,E'/import 1\nDEMO-A\nDEMO-Z')->>'text'='Thêm 1, trùng 1.';
END $$;
ROLLBACK;
