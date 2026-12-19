-- DEMO PHOTOS for the found reports. Run last, after test_data_E.sql and demo_data.sql, on the FindIt database.
-- The pictures are simple drawings in wwwroot/images/demo. Only reports without a photo get one.

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/backpack.svg' FROM found_report
WHERE item_name = 'Black backpack' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/phone.svg' FROM found_report
WHERE item_name = 'iPhone' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/keys.svg' FROM found_report
WHERE item_name = 'Set of keys' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/keys.svg' FROM found_report
WHERE item_name = 'Keychain' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/keys.svg' FROM found_report
WHERE item_name = 'Keys' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/charger.svg' FROM found_report
WHERE item_name = 'Laptop charger' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/scarf.svg' FROM found_report
WHERE item_name = 'Scarf' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/notebook.svg' FROM found_report
WHERE item_name = 'Notebook' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/sunglasses.svg' FROM found_report
WHERE item_name = 'Sunglasses' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/idcard.svg' FROM found_report
WHERE item_name = 'ID card' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/headphones.svg' FROM found_report
WHERE item_name = 'Headphones' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/pencil.svg' FROM found_report
WHERE item_name = 'Titanium Mechanical Pencil' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/messengerbag.svg' FROM found_report
WHERE item_name = 'Canvas Messenger Bag' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/hub.svg' FROM found_report
WHERE item_name = 'USB-C Docking Hub' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/thermos.svg' FROM found_report
WHERE item_name = 'Insulated Steel Thermos' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/calculator.svg' FROM found_report
WHERE item_name = 'Casio Scientific Calculator' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/beanie.svg' FROM found_report
WHERE item_name = 'Navy Knit Beanie' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/ssd.svg' FROM found_report
WHERE item_name = 'Portable SSD Drive' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/watch.svg' FROM found_report
WHERE item_name = 'Stainless Smartwatch' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/cardholder.svg' FROM found_report
WHERE item_name = 'Leather Cardholder' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/earbuds.svg' FROM found_report
WHERE item_name = 'Wireless Earbuds Case' AND found_id NOT IN (SELECT found_id FROM found_item_image);

INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT found_id, 1, '/images/demo/labcoat.svg' FROM found_report
WHERE item_name = 'Blue Lab Coat' AND found_id NOT IN (SELECT found_id FROM found_item_image);

