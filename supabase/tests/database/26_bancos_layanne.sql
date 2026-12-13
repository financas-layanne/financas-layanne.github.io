-- Padroes dos bancos desta dona (ESPECIFICACAO.md 15.2; migration
-- 20261213100001_bancos_layanne): aplicacao/resgate em CDB/RDB dentro da conta
-- corrente vira Guardar/Resgate da poupanca; o cartao do Itau registra o
-- pagamento da fatura como OUTROS ("PAGAMENTO COM SALDO", "PAGAMENTO PIX").
-- Descricoes ficticias no formato dos bancos (repositorio publico).
begin;

-- Mesmo preambulo dos demais testes (ver 01_calendario.sql).
set role postgres;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(16);

create function pg_temp.estado(i uuid) returns text language sql as $$
  select estado || '/' || coalesce(vinculo_tipo, '') from transacoes_bancarias where id = i;
$$;
create function pg_temp.papel(i uuid) returns text language sql as $$
  select c.papel || '/' || a.tipo from transacoes_bancarias t join avulsos a on a.id = t.vinculo_id
    join categorias c on c.id = a.categoria_id where t.id = i;
$$;

insert into auth.users (id, email) values ('aaaa2626-0000-0000-0000-000000000001', 'teste-bancos@local.test');
insert into config (user_id) values ('aaaa2626-0000-0000-0000-000000000001');

insert into transacoes_bancarias (id, user_id, pluggy_id, chave_dedupe, conta_pluggy_id, tipo_conta, data, valor, sentido, descricao, tipo_operacao) values
  -- Inter, conta corrente: CDB "Porquinho"
  ('26200000-0000-0000-0000-000000000001', 'aaaa2626-0000-0000-0000-000000000001', 'a1', 'a1', 'inter-cc', 'BANK', '2026-11-10', 100.00, 'despesa', 'APLICACAO CDB PORQUINHO', 'OUTROS'),
  ('26200000-0000-0000-0000-000000000002', 'aaaa2626-0000-0000-0000-000000000001', 'a2', 'a2', 'inter-cc', 'BANK', '2026-11-12',  40.00, 'receita', 'RESGATE CDB PORQ 123', 'OUTROS'),
  ('26200000-0000-0000-0000-000000000003', 'aaaa2626-0000-0000-0000-000000000001', 'a3', 'a3', 'inter-cc', 'BANK', '2026-11-13',  15.00, 'receita', 'ESTORNO APLICACAO', 'OUTROS'),
  -- Nubank, conta corrente: RDB
  ('26200000-0000-0000-0000-000000000004', 'aaaa2626-0000-0000-0000-000000000001', 'a4', 'a4', 'nu-cc', 'BANK', '2026-11-14', 70.00, 'despesa', 'Aplicação RDB', 'RESGATE_APLIC_FINANCEIRA'),
  ('26200000-0000-0000-0000-000000000005', 'aaaa2626-0000-0000-0000-000000000001', 'a5', 'a5', 'nu-cc', 'BANK', '2026-11-15', 30.00, 'receita', 'Resgate RDB', 'RESGATE_APLIC_FINANCEIRA'),
  -- Pix com a palavra "aplicacao" no texto nao e investimento
  ('26200000-0000-0000-0000-000000000006', 'aaaa2626-0000-0000-0000-000000000001', 'a6', 'a6', 'inter-cc', 'BANK', '2026-11-16', 25.00, 'despesa', 'PIX ENVIADO APLICACAO TERCEIRO', 'PIX'),
  -- Itau: pagamento da fatura dos dois lados, mesmo valor e dia
  ('26200000-0000-0000-0000-000000000007', 'aaaa2626-0000-0000-0000-000000000001', 'f1', 'f1', 'itau-cartao', 'CREDIT', '2026-11-04', 500.00, 'receita', 'PAGAMENTO COM SALDO', 'OUTROS'),
  ('26200000-0000-0000-0000-000000000008', 'aaaa2626-0000-0000-0000-000000000001', 'f2', 'f2', 'itau-cc', 'BANK', '2026-11-04', 500.00, 'despesa', 'PAGAMENTO DE FATURA', 'OUTROS'),
  ('26200000-0000-0000-0000-000000000009', 'aaaa2626-0000-0000-0000-000000000001', 'f3', 'f3', 'itau-cartao', 'CREDIT', '2026-10-04', 320.00, 'receita', 'PAGAMENTO PIX', 'OUTROS'),
  -- Estorno de compra no cartao do Itau, tambem OUTROS: nao e pagamento de fatura
  ('26200000-0000-0000-0000-000000000010', 'aaaa2626-0000-0000-0000-000000000001', 'f4', 'f4', 'itau-cartao', 'CREDIT', '2026-11-08', 60.00, 'receita', 'LOJA EXEMPLO CIDADE', 'OUTROS');

select casar_transacoes_bancarias('aaaa2626-0000-0000-0000-000000000001');

select is(pg_temp.estado('26200000-0000-0000-0000-000000000001'), 'confirmada/avulso', 'aplicacao no CDB e confirmada sozinha');
select is(pg_temp.papel('26200000-0000-0000-0000-000000000001'), 'guardar_poupanca/despesa', 'aplicacao = Guardar na poupanca (saida do ciclo)');
select is(pg_temp.estado('26200000-0000-0000-0000-000000000002'), 'confirmada/avulso', 'resgate do CDB e confirmado sozinho');
select is(pg_temp.papel('26200000-0000-0000-0000-000000000002'), 'resgate_poupanca/receita', 'resgate = Resgate da poupanca (entrada do ciclo)');
select is(pg_temp.papel('26200000-0000-0000-0000-000000000003'), 'resgate_poupanca/receita', 'estorno de aplicacao devolve o dinheiro: resgate');
select is(pg_temp.papel('26200000-0000-0000-0000-000000000004'), 'guardar_poupanca/despesa', 'aplicacao no RDB (Nubank) = Guardar');
select is(pg_temp.papel('26200000-0000-0000-0000-000000000005'), 'resgate_poupanca/receita', 'resgate do RDB (Nubank) = Resgate');
select is(pg_temp.estado('26200000-0000-0000-0000-000000000006'), 'para_revisar/', 'Pix com "aplicacao" no texto continua para revisar');
select is((select count(*)::int from v_fluxo where user_id = 'aaaa2626-0000-0000-0000-000000000001' and origem = 'avulso'), 5,
  'cada movimento de investimento conta uma vez so, pelo avulso');
select is((select count(*)::int from v_banco_provisorio where user_id = 'aaaa2626-0000-0000-0000-000000000001'
             and origem_id in ('26200000-0000-0000-0000-000000000001', '26200000-0000-0000-0000-000000000002')), 0,
  'e nao tambem como provisorio');

select ok(eh_pagamento_de_fatura((select t from transacoes_bancarias t where id = '26200000-0000-0000-0000-000000000007')),
  'Itau: "PAGAMENTO COM SALDO" (OUTROS) no cartao e pagamento de fatura');
select ok(eh_pagamento_de_fatura((select t from transacoes_bancarias t where id = '26200000-0000-0000-0000-000000000009')),
  'Itau: "PAGAMENTO PIX" (OUTROS) no cartao e pagamento de fatura');
select is(pg_temp.estado('26200000-0000-0000-0000-000000000007'), 'vinculada/liquidacao', 'lado do cartao vira liquidacao');
select is(pg_temp.estado('26200000-0000-0000-0000-000000000008'), 'vinculada/liquidacao', 'lado da conta (mesmo valor e dia) vira liquidacao e nao conta');
select ok(not eh_pagamento_de_fatura((select t from transacoes_bancarias t where id = '26200000-0000-0000-0000-000000000010')),
  'credito comum no cartao do Itau (OUTROS) nao e pagamento de fatura');
select is(pg_temp.estado('26200000-0000-0000-0000-000000000010'), 'para_revisar/', 'estorno no cartao continua para revisar');

select * from finish();
rollback;
