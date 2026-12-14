-- Regra AUTOMATICA de categoria (ESPECIFICACAO.md 15.5; migration
-- 20261213100003): uma regra marcada como automatica confirma sozinha a
-- transacao na categoria; regra comum continua so sugerindo (14.6).
-- Descricoes ficticias no formato dos bancos (repositorio publico).
begin;

-- Mesmo preambulo dos demais testes (ver 01_calendario.sql).
set role postgres;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(11);

create function pg_temp.estado(i uuid) returns text language sql as $$
  select estado || '/' || coalesce(vinculo_tipo, '') from transacoes_bancarias where id = i;
$$;
create function pg_temp.categoria(i uuid) returns text language sql as $$
  select c.nome || '/' || a.tipo || '/' || a.meio_pagamento from transacoes_bancarias t join avulsos a on a.id = t.vinculo_id
    join categorias c on c.id = a.categoria_id where t.id = i;
$$;

insert into auth.users (id, email) values ('aaaa2828-0000-0000-0000-000000000001', 'teste-regra@local.test');
insert into config (user_id) values ('aaaa2828-0000-0000-0000-000000000001');
insert into categorias (id, user_id, nome, tipo) values
  ('28c00000-0000-0000-0000-000000000001', 'aaaa2828-0000-0000-0000-000000000001', 'Transporte', 'despesa'),
  ('28c00000-0000-0000-0000-000000000002', 'aaaa2828-0000-0000-0000-000000000001', 'Assinaturas', 'despesa'),
  ('28c00000-0000-0000-0000-000000000003', 'aaaa2828-0000-0000-0000-000000000001', 'Lazer', 'despesa');

insert into regras_categoria (user_id, padrao, categoria_id, confirmacoes, ativa, automatica) values
  ('aaaa2828-0000-0000-0000-000000000001', 'uber', '28c00000-0000-0000-0000-000000000001', 2, true, true),
  -- automatica mas desativada
  ('aaaa2828-0000-0000-0000-000000000001', 'cinema exemplo', '28c00000-0000-0000-0000-000000000003', 2, false, true),
  -- comum (aprendida): so sugere
  ('aaaa2828-0000-0000-0000-000000000001', 'streaming exemplo', '28c00000-0000-0000-0000-000000000002', 3, true, false);

insert into transacoes_bancarias (id, user_id, pluggy_id, chave_dedupe, conta_pluggy_id, tipo_conta, data, valor, sentido, descricao, tipo_operacao, bloquear_auto) values
  ('28200000-0000-0000-0000-000000000001', 'aaaa2828-0000-0000-0000-000000000001', 'u1', 'u1', 'nu-cartao', 'CREDIT', '2026-11-10', 23.90, 'despesa', 'UBER* 1234', null, false),
  ('28200000-0000-0000-0000-000000000002', 'aaaa2828-0000-0000-0000-000000000001', 'u2', 'u2', 'inter-cc', 'BANK', '2026-11-11', 15.00, 'despesa', 'Uber', 'PIX', false),
  ('28200000-0000-0000-0000-000000000003', 'aaaa2828-0000-0000-0000-000000000001', 'u3', 'u3', 'nu-cartao', 'CREDIT', '2026-11-12', 42.00, 'despesa', 'UBER EATS PEDIDO', null, false),
  ('28200000-0000-0000-0000-000000000004', 'aaaa2828-0000-0000-0000-000000000001', 'u4', 'u4', 'nu-cartao', 'CREDIT', '2026-11-13', 23.90, 'receita', 'UBER* 1234', null, false),
  ('28200000-0000-0000-0000-000000000005', 'aaaa2828-0000-0000-0000-000000000001', 'u5', 'u5', 'nu-cartao', 'CREDIT', '2026-11-14', 18.00, 'despesa', 'UBER* 99', null, true),
  ('28200000-0000-0000-0000-000000000006', 'aaaa2828-0000-0000-0000-000000000001', 'u6', 'u6', 'nu-cartao', 'CREDIT', '2026-11-15', 30.00, 'despesa', 'CINEMA EXEMPLO SHOP', null, false),
  ('28200000-0000-0000-0000-000000000007', 'aaaa2828-0000-0000-0000-000000000001', 'u7', 'u7', 'nu-cartao', 'CREDIT', '2026-11-16', 39.90, 'despesa', 'STREAMING EXEMPLO', null, false);

select casar_transacoes_bancarias('aaaa2828-0000-0000-0000-000000000001');

select is(pg_temp.estado('28200000-0000-0000-0000-000000000001'), 'confirmada/avulso', 'Uber no cartao: confirmado sozinho pela regra automatica');
select is(pg_temp.categoria('28200000-0000-0000-0000-000000000001'), 'Transporte/despesa/credito', 'na categoria da regra, com o meio do cartao');
select is(pg_temp.categoria('28200000-0000-0000-0000-000000000002'), 'Transporte/despesa/debito', 'Uber pago na conta tambem (padrao igual: "uber")');
select is(pg_temp.estado('28200000-0000-0000-0000-000000000003'), 'para_revisar/', '"Uber Eats" tem outro padrao: continua para revisar');
select is(pg_temp.estado('28200000-0000-0000-0000-000000000004'), 'para_revisar/', 'entrada com o mesmo texto (estorno) nao vira gasto');
select is(pg_temp.estado('28200000-0000-0000-0000-000000000005'), 'para_revisar/', 'transacao que voce desfez (bloquear_auto) nao e reconfirmada');
select is(pg_temp.estado('28200000-0000-0000-0000-000000000006'), 'para_revisar/', 'regra automatica desativada nao age');
select is(pg_temp.estado('28200000-0000-0000-0000-000000000007'), 'para_revisar/', 'regra comum nao confirma sozinha (14.6)...');
select is((select categoria_sugerida_id from transacoes_bancarias where id = '28200000-0000-0000-0000-000000000007'),
  '28c00000-0000-0000-0000-000000000002'::uuid, '...so sugere a categoria');
-- Variacao desconhecida ("uber trip"): nao confirma, mas ja sugere Transporte
insert into transacoes_bancarias (id, user_id, pluggy_id, chave_dedupe, conta_pluggy_id, tipo_conta, data, valor, sentido, descricao, tipo_operacao, bloquear_auto) values
  ('28200000-0000-0000-0000-000000000008', 'aaaa2828-0000-0000-0000-000000000001', 'u8', 'u8', 'nu-cartao', 'CREDIT', '2026-11-17', 12.00, 'despesa', 'UBER *TRIP 55', null, false);
select casar_transacoes_bancarias('aaaa2828-0000-0000-0000-000000000001');
select is((select estado || '/' || (categoria_sugerida_id = '28c00000-0000-0000-0000-000000000001')::text from transacoes_bancarias
           where id = '28200000-0000-0000-0000-000000000008'), 'para_revisar/true',
  'variacao "uber trip": fica para revisar, com Transporte sugerido');
select is((select count(*)::int from v_fluxo where user_id = 'aaaa2828-0000-0000-0000-000000000001' and origem = 'avulso'), 2,
  'cada Uber confirmado conta uma vez, pelo avulso');

select * from finish();
rollback;
