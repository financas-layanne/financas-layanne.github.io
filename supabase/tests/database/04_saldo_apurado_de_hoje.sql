-- Saldo apurado num dia qualquer (migration 20261126000001), com a regra
-- deste app (salario no 5o dia util, ciclo fixo de 04 a 03; cartao fecha 1 e
-- vence 8; migrations 20261213100000/100001/100002).
-- Usuario 1, cenario em 2030: ciclo de agosto/2030 = 04/08 a 03/09. Saldo de
-- R$ 500 lido em 06/08/2030:
--   credito  -300, compra 10/07 -> fecha 01/08, vence 08/08       : pendente
--   pix      -100, em 05/08                                     : nao
--   pix       -50, em 06/08 (no proprio dia da leitura)          : nao
--   pix     +1000, em 20/08                                     : pendente
--   boleto   -200, em 25/08                                     : pendente
--   pendente = 500 -> saldo no fim do ciclo = 1000
-- Usuario 2: salario de folha de outubro/2026 cai no 5o dia util (terca
-- 06/10), dois dias depois do inicio do ciclo (04/10). Saldo lido na segunda
-- 05/10 ja e do ciclo de outubro, com o salario ainda pendente.
begin;

-- No cloud, `supabase test db --linked` conecta com um usuario temporario
-- (cli_login_postgres) sem acesso ao schema `extensions`, onde mora o pgTAP:
-- o Postgres ignora o schema e responde "function plan does not exist".
-- Assumir `postgres` (o mesmo papel do teste local) resolve; vale so ate o
-- rollback do fim.
set role postgres;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(19);

insert into auth.users (id, email)
values ('44444444-4444-4444-4444-444444444444', 'teste-apuracao@local.test');

insert into config (user_id) values ('44444444-4444-4444-4444-444444444444');
select is((select (dia_fechamento, dia_vencimento)::text from config where user_id = '44444444-4444-4444-4444-444444444444'), '(1,8)',
  'config nova nasce com fecha 1 / vence 8 (padrao desta dona)');

insert into categorias (user_id, nome, tipo) values
  ('44444444-4444-4444-4444-444444444444', 'Geral', 'despesa'),
  ('44444444-4444-4444-4444-444444444444', 'Salario', 'receita');

insert into avulsos (user_id, data, descricao, tipo, categoria_id, meio_pagamento, valor)
select '44444444-4444-4444-4444-444444444444', x.d::date, x.descr, x.tipo::tipo_lancamento, c.id,
       x.meio::meio_pagamento, x.v
from (values
  ('2030-07-10', 'Compra credito', 'despesa', 'credito',  300.00),
  ('2030-08-05', 'Pix antes',      'despesa', 'pix',      100.00),
  ('2030-08-06', 'Pix no dia',     'despesa', 'pix',       50.00),
  ('2030-08-20', 'Entrada depois', 'receita', 'pix',     1000.00),
  ('2030-08-25', 'Boleto depois',  'despesa', 'boleto',   200.00)
) as x(d, descr, tipo, meio, v)
join categorias c
  on c.user_id = '44444444-4444-4444-4444-444444444444' and c.tipo = x.tipo::tipo_lancamento;

select is(
  (select count(*)::int from v_fluxo
   where user_id = '44444444-4444-4444-4444-444444444444' and ciclo = '2030-08-01'),
  5, 'os cinco lancamentos caem no ciclo de agosto/2030');
select is(
  (select data_caixa from v_fluxo
   where user_id = '44444444-4444-4444-4444-444444444444' and descricao = 'Compra credito'),
  '2030-08-08'::date, 'data de caixa do credito e o vencimento da fatura (08/08), nao a data da compra');

insert into saldos (user_id, ciclo, valor_apurado, data_apuracao)
values ('44444444-4444-4444-4444-444444444444', '2030-08-01', 500.00, '2030-08-06');

select is(
  (select pendente from v_ancora_saldo where user_id = '44444444-4444-4444-4444-444444444444'),
  500.00::numeric, 'pendente: entrada futura (+1000), boleto futuro (-200) e fatura que vence 08/08 (-300)');
select is(
  (select saldo_fim_ciclo from v_ancora_saldo where user_id = '44444444-4444-4444-4444-444444444444'),
  1000.00::numeric, 'saldo esperado no fim do ciclo = lido no banco + pendente');
select is(
  (select saldo_acumulado from v_saldo_acumulado
   where user_id = '44444444-4444-4444-4444-444444444444' and ciclo = '2030-08-01'),
  1000.00::numeric, 'acumulado do ciclo da ancora parte do saldo do fim do ciclo');
select is(
  (select saldo_acumulado from v_saldo_acumulado
   where user_id = '44444444-4444-4444-4444-444444444444' and ciclo = '2030-09-01'),
  1000.00::numeric, 'setembro sem movimento mantem o saldo');

update saldos set data_apuracao = null
where user_id = '44444444-4444-4444-4444-444444444444';

select is(
  (select saldo_fim_ciclo from v_ancora_saldo where user_id = '44444444-4444-4444-4444-444444444444'),
  500.00::numeric, 'saldo antigo sem data mantem o significado de fim de ciclo (nada pendente)');

-- Usuario 2: salario no 5o dia util
insert into auth.users (id, email)
values ('45454545-4545-4545-4545-454545454545', 'teste-apuracao-2@local.test');
insert into config (user_id) values ('45454545-4545-4545-4545-454545454545');
insert into categorias (id, user_id, nome, tipo) values
  ('45000000-0000-0000-0000-000000000001', '45454545-4545-4545-4545-454545454545', 'Salario', 'receita');
insert into recorrentes (user_id, descricao, tipo, categoria_id, meio_pagamento, valor_previsto, dia_referencia, data_inicio)
values ('45454545-4545-4545-4545-454545454545', 'Salario', 'receita', '45000000-0000-0000-0000-000000000001',
        'folha', 3000.00, 4, '2026-09-04');

select is(
  (select data_caixa from v_fluxo
   where user_id = '45454545-4545-4545-4545-454545454545' and ciclo = '2026-10-01'),
  '2026-10-06'::date, 'salario de outubro tem data de caixa no 5o dia util (terca 06/10)');

insert into saldos (user_id, ciclo, valor_apurado, data_apuracao)
values ('45454545-4545-4545-4545-454545454545', ciclo('2026-10-05'), 500.00, '2026-10-05');

select is((select ciclo from v_ancora_saldo where user_id = '45454545-4545-4545-4545-454545454545'),
  '2026-10-01'::date, 'leitura da segunda 05/10 ja e do ciclo de outubro');
select is((select pendente from v_ancora_saldo where user_id = '45454545-4545-4545-4545-454545454545'),
  3000.00::numeric, 'salario de 06/10 ainda pendente na leitura de 05/10');
select is((select saldo_acumulado from v_saldo_acumulado
           where user_id = '45454545-4545-4545-4545-454545454545' and ciclo = '2026-10-01'),
  3500.00::numeric, 'outubro termina com o lido mais o salario');

-- dia_no_ciclo: ciclo de setembro/2026 vai de 04/09 a 03/10 (fronteira fixa).
select is(dia_no_ciclo('2026-09-01', 10), '2026-09-10'::date, 'dia 10 cai em setembro');
select is(dia_no_ciclo('2026-09-01', 4), '2026-09-04'::date, 'dia 4 e o primeiro dia do ciclo');
select is(dia_no_ciclo('2026-09-01', 2), '2026-10-02'::date, 'dia 2 cai em 02/10, dentro do ciclo de setembro');
select is(dia_no_ciclo('2026-09-01', 3), '2026-10-03'::date, 'dia 3 cai em 03/10, ultimo dia do ciclo');
select is(dia_no_ciclo('2026-10-01', 2), '2026-11-02'::date, 'ciclo de outubro: dia 2 cai em 02/11 (uma vez so por ciclo)');
select is(dia_no_ciclo('2026-02-01', 30), '2026-02-28'::date, 'dia 30 em fevereiro e limitado ao fim do mes');
select is(dia_no_ciclo('2026-01-01', 31), '2026-01-31'::date, 'dia 31 em janeiro');

select * from finish();
rollback;
