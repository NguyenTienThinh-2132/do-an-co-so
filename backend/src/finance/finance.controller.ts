import {
  Body,
  Controller,
  Delete,
  Get,
  Headers,
  Inject,
  Param,
  Post,
  Put,
  Query,
} from '@nestjs/common';
import { FinanceService } from './finance.service.js';
@Controller('finance')
export class FinanceController {
  constructor(
    @Inject(FinanceService) private readonly finance: FinanceService,
  ) {}
  @Get('overview') overview(
    @Query('start') start: unknown,
    @Query('end') end: unknown,
    @Query('month') month?: unknown,
  ) {
    return this.finance.overview(start, end, month);
  }
  @Get('planning') planning(
    @Query('start') start: unknown,
    @Query('end') end: unknown,
    @Query('month') month: unknown,
  ) {
    return this.finance.planning(start, end, month);
  }
  @Put('budget') budget(@Body() body: Record<string, unknown>, @Headers('idempotency-key') key: unknown) {
    return this.finance.setBudget(body, key);
  }
  @Post('planned') createPlanned(@Body() body: Record<string, unknown>, @Headers('idempotency-key') key: unknown) {
    return this.finance.savePlanned(null, body, key);
  }
  @Put('planned/:id') updatePlanned(@Param('id') id: string, @Body() body: Record<string, unknown>, @Headers('idempotency-key') key: unknown) {
    return this.finance.savePlanned(id, body, key);
  }
  @Delete('planned/:id') cancelPlanned(@Param('id') id: string, @Headers('idempotency-key') key: unknown) {
    return this.finance.cancelPlanned(id, key);
  }
  @Post('planned/:id/confirm') confirmPlanned(@Param('id') id: string, @Body() body: Record<string, unknown>, @Headers('idempotency-key') key: unknown) {
    return this.finance.confirmPlanned(id, body, key);
  }
  @Post('transfers') transfer(@Body() body: Record<string, unknown>, @Headers('idempotency-key') key: unknown) {
    return this.finance.transfer(body, key);
  }
  @Put('jars/:id/settings') settings(@Param('id') id: string, @Body() body: Record<string, unknown>, @Headers('idempotency-key') key: unknown) {
    return this.finance.configureJar(id, body, key);
  }
  @Get('jars') jars() {
    return this.finance.jars();
  }
  @Get('expense-sources') sources() {
    return this.finance.sources();
  }
  @Post('expenses') expense(
    @Body() b: Record<string, unknown>,
    @Headers('idempotency-key') k: unknown,
  ) {
    return this.finance.expense(b, k);
  }
  @Post('incomes') income(
    @Body() b: Record<string, unknown>,
    @Headers('idempotency-key') k: unknown,
  ) {
    return this.finance.income(b, k);
  }
  @Put('transactions/:id') updateTransaction(
    @Param('id') id: string,
    @Body() b: Record<string, unknown>,
    @Headers('idempotency-key') k: unknown,
  ) {
    return this.finance.updateTransaction(id, b, k);
  }
  @Delete('transactions/:id') deleteTransaction(
    @Param('id') id: string,
    @Headers('idempotency-key') k: unknown,
  ) {
    return this.finance.deleteTransaction(id, k);
  }
  @Post('expense-matches') expenseMatches(@Body() b: Record<string, unknown>) {
    return this.finance.expenseMatches(b);
  }
  @Post('expense-reconciliation') reconcileExpense(
    @Body() b: Record<string, unknown>,
    @Headers('idempotency-key') k: unknown,
  ) {
    return this.finance.reconcileExpense(b, k);
  }
  @Post('jars') addJar(
    @Body() b: Record<string, unknown>,
    @Headers('idempotency-key') k: unknown,
  ) {
    return this.finance.addJar(b, k);
  }
  @Put('jars/ratios') ratios(
    @Body() b: Record<string, unknown>,
    @Headers('idempotency-key') k: unknown,
  ) {
    return this.finance.ratios(b, k);
  }
  @Delete('jars/:id') deleteJar(
    @Param('id') id: string,
    @Body() b: Record<string, unknown>,
    @Headers('idempotency-key') k: unknown,
  ) {
    return this.finance.deleteJar(id, b, k);
  }
  @Post('allocations') allocate(
    @Body() b: Record<string, unknown>,
    @Headers('idempotency-key') k: unknown,
  ) {
    return this.finance.allocate(b, k);
  }
}
