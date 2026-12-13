-- Contas fixas que vencem perto da virada do ciclo (dia 4), pagas um ou dois
-- dias antes ou depois (migration 20261213100001, ESPECIFICACAO.md 15.1).
-- Regressao achada na auditoria: com a fronteira acompanhando o salario
-- antecipado, um ciclo ficava com dois pagamentos e o vizinho com nenhum.
begin;

-- Mesmo preambulo dos demais testes (ver 01_calendario.sql).
set role postgres;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(12);

insert into auth.users (id, email) values ('aaaa2727-0000-0000-0000-000000000001', 'teste-virada@local.test');
insert into config (user_id) values ('aaaa2727-0000-0000-0000-000000000001');
insert into categorias (id, user_id, nome, tipo) values
  ('27000000-0000-0000-0000-000000000001', 'aaaa2727-0000-0000-0000-000000000001', 'Casa', 'despesa');
insert into recorrentes (id, user_id, descricao, tipo, categoria_id, meio_pagamento, valor_previsto, dia_referencia, data_inicio) values
  ('27100000-0000-0000-0000-000000000002', 'aaaa2727-0000-0000-0000-000000000001', 'Escola', 'despesa',
   '27000000-0000-0000-0000-000000000001', 'debito', 200, 2, '2026-08-04'),
  ('27100000-0000-0000-0000-000000000004', 'aaaa2727-0000-0000-0000-000000000001', 'Plano de saude', 'despesa',
   '27000000-0000-0000-0000-000000000001', 'debito', 400, 4, '2026-08-04');

insert into transacoes_bancarias (user_id, pluggy_id, chave_dedupe, conta_pluggy_id, tipo_conta, data, valor, sentido, descricao, meio_inferido)
select 'aaaa2727-0000-0000-0000-000000000001', 'p' || v || d, 'k' || v || d, 'conta', 'BANK', d::date, v, 'despesa',
       'DEBITO AUTOMATICO ' || v, 'debito'
from (values (200, '2026-09-02'), (200, '2026-10-02'), (200, '2026-11-02'), (200, '2026-12-02'),
             (400, '2026-09-04'), (400, '2026-10-05'), (400, '2026-11-04'), (400, '2026-12-03'), (400, '2027-01-04')) x(v, d);

select casar_transacoes_bancarias('aaaa2727-0000-0000-0000-000000000001');

create function pg_temp.ciclo_pago(v numeric, d date) returns date language sql as $$
  select e.ciclo from transacoes_bancarias t join execucoes e on e.id = t.vinculo_id
  where t.user_id = 'aaaa2727-0000-0000-0000-000000000001' and t.valor = v and t.data = d;
$$;

select is((select count(*)::int from transacoes_bancarias
           where user_id = 'aaaa2727-0000-0000-0000-000000000001' and estado = 'para_revisar'), 0,
  'nenhum debito fica orfao');
-- Escola, dia 2: o dia 2 pertence ao ciclo do mes anterior (ciclo de 04 a 03)
select is(pg_temp.ciclo_pago(200, '2026-09-02'), '2026-08-01'::date, 'escola 02/09 -> agosto');
select is(pg_temp.ciclo_pago(200, '2026-10-02'), '2026-09-01'::date, 'escola 02/10 (sexta do salario antecipado) -> setembro');
select is(pg_temp.ciclo_pago(200, '2026-11-02'), '2026-10-01'::date, 'escola 02/11 -> outubro');
select is(pg_temp.ciclo_pago(200, '2026-12-02'), '2026-11-01'::date, 'escola 02/12 -> novembro');
-- Plano, dia 4: atrasado (05/10) e adiantado (03/12) ficam no proprio mes
select is(pg_temp.ciclo_pago(400, '2026-09-04'), '2026-09-01'::date, 'plano 04/09 -> setembro');
select is(pg_temp.ciclo_pago(400, '2026-10-05'), '2026-10-01'::date, 'plano 05/10 (dia 4 foi domingo) -> outubro');
select is(pg_temp.ciclo_pago(400, '2026-11-04'), '2026-11-01'::date, 'plano 04/11 -> novembro');
select is(pg_temp.ciclo_pago(400, '2026-12-03'), '2026-12-01'::date, 'plano 03/12, um dia antes -> dezembro, nao novembro');
select is(pg_temp.ciclo_pago(400, '2027-01-04'), '2027-01-01'::date, 'plano 04/01 -> janeiro');

-- Opcoes de vinculo oferecem o ciclo vizinho quando o da data ja esta pago
update transacoes_bancarias set estado = 'para_revisar', vinculo_tipo = null, vinculo_id = null
 where user_id = 'aaaa2727-0000-0000-0000-000000000001' and valor = 400 and data = '2026-12-03';
delete from execucoes where user_id = 'aaaa2727-0000-0000-0000-000000000001' and ciclo = '2026-12-01'
   and recorrente_id = '27100000-0000-0000-0000-000000000004';
set request.jwt.claim.sub = 'aaaa2727-0000-0000-0000-000000000001';
set request.jwt.claims = '{"aal":"aal2"}';
select is((select o ->> 'ciclo' from jsonb_array_elements(opcoes_de_vinculo(
             (select id from transacoes_bancarias where user_id = 'aaaa2727-0000-0000-0000-000000000001'
                and valor = 400 and data = '2026-12-03'))) o
           where o ->> 'tipo' = 'recorrente'), '2026-12-01',
  'debito adiantado de 03/12 tem a opcao do plano de dezembro');
select ok(not exists (select 1 from jsonb_array_elements(opcoes_de_vinculo(
             (select id from transacoes_bancarias where user_id = 'aaaa2727-0000-0000-0000-000000000001'
                and valor = 400 and data = '2026-12-03'))) o
           where o ->> 'ciclo' = '2026-11-01'),
  'e nao a de novembro, ja paga');

select * from finish();
rollback;
