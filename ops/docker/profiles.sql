
-- Hồ sơ hư cấu cho máy cài mới. Không chép hash đăng nhập hay nội dung khám từ máy tác giả.
INSERT INTO public.doctor(name,age,"dateOfBirth",gender,phone,address,email,specialty,experience,description,avatar)
SELECT n,extract(year from age(current_date,b::date)),b::date,g,'000080000'||i,'Phòng '||i||' · Trung tâm mô phỏng', 'bs'||i||'@demo.invalid','Da liễu',e,'Hồ sơ minh họa · tư vấn và tiếp nhận tại phòng '||i,'/doctor/'||i||'/avatar/bs-'||f||'.png'
FROM (VALUES (1,'Nguyễn Minh An','1985-04-02','male',10,'an'),(2,'Lê Hà Linh','1988-02-04','female',8,'linh'),(3,'Trần Đức Minh','1986-05-07','male',9,'minh')) v(i,n,b,g,e,f) ORDER BY i;
INSERT INTO public.patient(name,"birthDate",gender,phone,email,address,cccd,"hasBhyt",bhyt)
SELECT n,b::date,g,'000090000'||i,'bn'||i||'@demo.invalid','Số '||i||' đường Mô Phỏng, khu thử nghiệm','00000000000'||i,i<>2,case when i<>2 then '000000000'||i end
FROM (VALUES (1,'Đỗ Ngọc Mai','2001-03-14','female'),(2,'Lê Trọng Nam','2000-09-01','male'),(3,'Trần Thu Hạ','1997-12-02','female')) v(i,n,b,g) ORDER BY i;
