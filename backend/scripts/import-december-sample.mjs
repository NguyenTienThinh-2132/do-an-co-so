import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import pg from 'pg';
import { PrismaPg } from '@prisma/adapter-pg';
import { PrismaClient } from '../dist/generated/prisma/client.js';

const config = JSON.parse(readFileSync(new URL('../.env.native-cluster.json', import.meta.url), 'utf8'));
const database = 'finai_sample_data';
const bookId = '00000000-0000-4000-8000-000000000003';
const options = { host: '127.0.0.1', port: config.port, user: config.adminUser, password: config.adminPassword, database };
const tasks = [["Hoàn thành báo cáo tháng",10,"08:00","10:00","high","inProgress","Khẩn cấp"],
  ["Họp nhóm dự án",10,"10:30","11:30","high","completed"],
  ["Thiết kế giao diện website",10,"13:00","16:00","high","inProgress"],
  ["Đọc tài liệu chuyên ngành",11,"08:00","09:30","medium","pending"],
  ["Kiểm tra email",11,"09:30","10:00","low","completed"],
  ["Hoàn thiện chức năng đăng nhập",11,"13:00","17:00","high","inProgress","Khẩn cấp"],
  ["Sao lưu dữ liệu",12,"08:00","09:00","high","pending"],
  ["Học lập trình React",12,"14:00","16:00","medium","inProgress"],
  ["Dọn dẹp không gian làm việc",12,"17:00","17:30","low","completed"],
  ["Nộp báo cáo dự án",13,"08:00","11:00","high","pending","Khẩn cấp"]];
const transactions = [["Lương tháng 12",15000000,1,"Công ty ABC","other"],
  ["Tiền thuê nhà",-3500000,2,"Tiền thuê phòng","housing"],
  ["Ăn uống",-150000,3,"Ăn trưa","food"],
  ["Làm thêm ngoài giờ",1500000,4,"Dự án freelance","other"],
  ["Tiền điện",-450000,5,"Hóa đơn điện","housing"],
  ["Tiền nước",-120000,5,"Hóa đơn nước","housing"],
  ["Mua sách",-350000,6,"Sách lập trình","other"],
  ["Thưởng dự án",2000000,7,"Công ty ABC","other"],
  ["Đổ xăng",-100000,8,"Xăng xe máy","transport"],
  ["Bán đồ cũ",800000,9,"Bán bàn phím cũ","other"],
  ["Mua thực phẩm",-500000,10,"Siêu thị","food"],
  ["Thanh toán Internet",-220000,10,"Cước Internet","housing"],
  ["Nhận tiền hoàn ứng",600000,11,"Hoàn ứng công tác","other"],
  ["Mua quần áo",-750000,11,"Cửa hàng thời trang","shopping"],
  ["Tiền khám phá, giải trí",-300000,12,"Xem phim, cà phê","other"]];
const date = (day, time) => new Date(`2026-12-${String(day).padStart(2, '0')}T${time}:00+07:00`);
const id = (group, index) => `20261210-0000-4000-800${group}-${String(index + 1).padStart(12, '0')}`;
const sql = new pg.Client(options);
await sql.connect();
try {
  const { rows: [identity] } = await sql.query(`SELECT current_setting('data_directory') AS dir,
    shobj_description(oid, 'pg_database') AS marker FROM pg_database WHERE datname = current_database()`);
  if (resolve(identity.dir).toLowerCase() !== resolve(config.dataDirectory).toLowerCase() ||
      identity.marker !== 'FinAI persistent sample data') throw new Error('Unexpected sample database');
} finally {
  await sql.end();
}
const prisma = new PrismaClient({ adapter: new PrismaPg(options) });
try {
  const result = await prisma.$transaction(async (db) => {
    await db.$queryRaw`SELECT id FROM finance_books WHERE id = ${bookId}::uuid FOR UPDATE`;
    const book = await db.financeBook.findUniqueOrThrow({ where: { id: bookId } });
    if (!book.isDemo) throw new Error('Expected sample finance book');
    const taskResult = await db.task.createMany({ skipDuplicates: true,
      data: tasks.map(([title, day, start, end, priority, status, description], index) => ({
        id: id(1, index), title, priority, status, description,
        startAt: date(day, start), endAt: date(day, end),
      })),
    });
    const financeResult = await db.financeTransaction.createMany({ skipDuplicates: true,
      data: transactions.map(([title, amount, day, note, category], index) => ({
        id: id(2, index), bookId, title, amount: BigInt(amount), note, category, occurredAt: date(day, '12:00'),
      })),
    });
    if (financeResult.count) await db.financeBook.update({ where: { id: bookId }, data: { revision: { increment: 1 } } });
    return {
      addedTasks: taskResult.count,
      addedTransactions: financeResult.count,
      verifiedTasks: await db.task.count({ where: { id: { in: tasks.map((_, i) => id(1, i)) } } }),
      verifiedTransactions: await db.financeTransaction.count({ where: { bookId, id: { in: transactions.map((_, i) => id(2, i)) } } }),
    };
  });
  console.log(JSON.stringify(result));
} finally {
  await prisma.$disconnect();
}
