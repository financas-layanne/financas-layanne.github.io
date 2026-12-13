-- Portao 1 (ESPECIFICACAO.md secao 10): funcoes de calendario contra casos
-- conhecidos. Regra deste app (migrations 20261213100000/100001, secao 15.1):
-- salario no 5o dia util (migration 20261213100002; sabado/sem banco antecipa
-- o deposito), fronteira do ciclo fixa: o ciclo M vai de 04/M a 03/M+1.
-- Usuario 1 tem cartao fecha 27/vence 4; usuario 3, o padrao novo fecha 1/vence 8.
-- Datas de referencia: calendario real de 2026 (dias da semana conferidos
-- fora do banco, independentemente da formula em teste).
begin;

-- No cloud, `supabase test db --linked` conecta com um usuario temporario
-- (cli_login_postgres) sem acesso ao schema `extensions`, onde mora o pgTAP:
-- o Postgres ignora o schema e responde "function plan does not exist".
-- Assumir `postgres` (o mesmo papel do teste local) resolve; vale so ate o
-- rollback do fim.
set role postgres;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(43);

-- Fixture: config de um usuario de teste, necessaria para fatura_fecha /
-- fatura_vence / ciclo_caixa(credito), que leem a linha de config do usuario.
insert into auth.users (id, email)
values ('11111111-1111-1111-1111-111111111111', 'teste-calendario@local.test');

insert into config (user_id, dia_fechamento, dia_vencimento, horizonte_meses)
values ('11111111-1111-1111-1111-111111111111', 27, 4, 3);

-- As funcoes sem uid usam o usuario logado (migration 20261128000001).
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
set request.jwt.claims = '{"aal":"aal2"}'; -- sessao com MFA (migration 20261130000001)

-- Segundo usuario com outro cartao: prova que cada um le a PROPRIA config
-- mesmo sem RLS (role postgres), o bug que o teste 04 pegou no projeto v2.
insert into auth.users (id, email)
values ('22222222-2222-2222-2222-222222222222', 'teste-calendario-2@local.test');
insert into config (user_id, dia_fechamento, dia_vencimento, horizonte_meses)
values ('22222222-2222-2222-2222-222222222222', 10, 20, 3);

select is(fatura_vence('2026-09-10'::date, '11111111-1111-1111-1111-111111111111'), '2026-10-04'::date,
  'usuario 1 (fecha 27, vence 4): compra 10/set vence 04/out');
select is(fatura_vence('2026-09-10'::date, '22222222-2222-2222-2222-222222222222'), '2026-09-20'::date,
  'usuario 2 (fecha 10, vence 20): compra 10/set fecha 10/set e vence 20/set (mesmo mes) -- cada um le a propria config');
select is(ciclo_caixa('2026-09-10'::date, 'credito'::meio_pagamento), '2026-10-01'::date,
  'versao sem uid usa o usuario logado (usuario 1), nao uma linha qualquer');

-- data_recebimento: 5o dia util (segunda a sabado, sem domingos e feriados
-- nacionais); sabado ou dia sem banco antecipa o deposito. Valores calculados
-- fora do banco (script independente) e conferidos no calendario de 2026.
select is(data_recebimento('2026-01-01'), '2026-01-07'::date, 'jan/2026: 01/jan feriado; 02,03(sab),05,06,07 -> quarta 07');
select is(data_recebimento('2026-02-01'), '2026-02-06'::date, 'fev/2026: 02 a 06 -> sexta 06');
select is(data_recebimento('2026-03-01'), '2026-03-06'::date, 'mar/2026: 02 a 06 -> sexta 06');
select is(data_recebimento('2026-04-01'), '2026-04-07'::date, 'abr/2026: Sexta-feira Santa (03/abr) nao conta -> terca 07');
select is(data_recebimento('2026-05-01'), '2026-05-07'::date, 'mai/2026: 01/mai feriado; 02(sab),04,05,06,07 -> quinta 07');
select is(data_recebimento('2026-06-01'), '2026-06-05'::date, 'jun/2026: 01 a 05 -> sexta 05');
select is(data_recebimento('2026-07-01'), '2026-07-06'::date, 'jul/2026: 01,02,03,04(sab),06 -> segunda 06');
select is(data_recebimento('2026-08-01'), '2026-08-06'::date, 'ago/2026: 01(sab),03,04,05,06 -> quinta 06');
select is(data_recebimento('2026-09-01'), '2026-09-04'::date, 'set/2026: 5o dia util e o sabado 05 -> deposito na sexta 04');
select is(data_recebimento('2026-10-01'), '2026-10-06'::date, 'out/2026: 01,02,03(sab),05,06 -> terca 06');
select is(data_recebimento('2026-11-01'), '2026-11-06'::date, 'nov/2026: 02/nov feriado; 5o dia util sabado 07 -> sexta 06');
select is(data_recebimento('2026-12-01'), '2026-12-04'::date, 'dez/2026: 5o dia util sabado 05 -> sexta 04 (bate com o deposito real)');
select is(data_recebimento('2028-02-17'), '2028-02-04'::date, 'fev/2028: qualquer dia do mes devolve o recebimento daquele mes');
select is(pascoa(2026), '2026-04-05'::date, 'pascoa 2026 = 05/abr');
select ok(sem_expediente_bancario('2027-02-08') and not feriado_nacional('2027-02-08'), 'segunda de Carnaval 2027: sem banco, mas nao e feriado legal');

-- ciclo(): o salario abre o ciclo do proprio mes
select is(ciclo('2026-09-10'::date), '2026-09-01'::date, 'ciclo: 10/set, depois do salario de 04/set, e do ciclo de setembro');
select is(ciclo('2026-09-04'::date), '2026-09-01'::date, 'ciclo: no dia exato do recebimento (04/set) ja e do ciclo de setembro');
select is(ciclo('2026-09-03'::date), '2026-08-01'::date, 'ciclo: 03/set, vespera do salario, ainda e do ciclo de agosto');
select is(ciclo('2026-10-02'::date), '2026-09-01'::date, 'ciclo: 02/out ainda e setembro: a fronteira e fixa no dia 4');
select is(ciclo('2026-10-04'::date), '2026-10-01'::date, 'ciclo: 04/out (domingo) ja e outubro');
select is(ciclo('2026-01-01'::date), '2025-12-01'::date, 'ciclo: virada de ano -- 01/jan/2026 ainda e do ciclo de dezembro/2025');

-- Casos de validacao (secao 4, refeitos para esta regra)
select is(ciclo_caixa('2026-09-10'::date, 'credito'::meio_pagamento), '2026-10-01'::date,
  'credito em 10/set fecha 27/set, vence 04/out -> ciclo de outubro');
select is(ciclo_caixa('2026-09-10'::date, 'pix'::meio_pagamento), '2026-09-01'::date,
  'pix em 10/set -> ciclo de setembro, financiado pelo salario de 04/set');
select is(ciclo_caixa('2026-09-03'::date, 'pix'::meio_pagamento), '2026-08-01'::date,
  'pix em 03/set (vespera do salario) -> ainda o ciclo de agosto');
select is(ciclo_caixa('2026-09-27'::date, 'credito'::meio_pagamento), '2026-10-01'::date,
  'credito em 27/set (dia do fechamento) vence 04/out -> ciclo de outubro');
select is(ciclo_caixa('2026-09-28'::date, 'credito'::meio_pagamento), '2026-11-01'::date,
  'credito em 28/set (apos o fechamento) fecha 27/out, vence 04/nov -> ciclo de novembro, nao outubro');

-- Janela critica de fechamento (dias 27-30)
select is(fatura_fecha('2026-09-27'::date), '2026-09-27'::date, 'compra no dia exato do fechamento (27) fecha no mesmo mes');
select is(fatura_fecha('2026-09-28'::date), '2026-10-27'::date, 'compra um dia apos o fechamento (28) vai para a fatura do mes seguinte');
select is(fatura_fecha('2026-04-30'::date), '2026-05-27'::date, 'compra no ultimo dia de um mes de 30 dias vai para a fatura seguinte');

-- Intervalo do ciclo (ciclo_inicio/ciclo_fim) e vencimento dentro dele
select is(ciclo_inicio('2026-10-01'::date), '2026-10-04'::date, 'ciclo de outubro comeca em 04/out mesmo com o deposito antecipado para 02/out');
select is(ciclo_fim('2026-10-01'::date), '2026-11-03'::date, 'ciclo de outubro termina em 03/nov');
select is(ciclo_fim('2026-09-01'::date) + 1, ciclo_inicio('2026-10-01'::date), 'ciclos consecutivos encostados, sem buraco nem sobreposicao');
select is(ciclo_inicio('2026-12-01'::date), '2026-12-04'::date, 'ciclo de dezembro comeca em 04/dez');
select is(ciclo_fim('2026-12-01'::date), '2027-01-03'::date, 'ciclo de dezembro atravessa o ano e termina em 03/jan/2027');
-- Cartoes desta dona: fecham no dia 1 e vencem no mesmo mes (usuario 3: 1/8)
insert into auth.users (id, email)
values ('33333333-3333-3333-3333-333333333331', 'teste-calendario-3@local.test');
insert into config (user_id) values ('33333333-3333-3333-3333-333333333331');
select is((select (dia_fechamento, dia_vencimento)::text from config where user_id = '33333333-3333-3333-3333-333333333331'),
  '(1,8)', 'config nova nasce com fecha 1 / vence 8');
select is(fatura_vence('2026-09-10'::date, '33333333-3333-3333-3333-333333333331'), '2026-10-08'::date,
  'fecha 1/vence 8: compra 10/set fecha 01/out e vence 08/out (nao 08/nov)');
select is(fatura_vence('2026-10-01'::date, '33333333-3333-3333-3333-333333333331'), '2026-10-08'::date,
  'fecha 1/vence 8: compra no dia do fechamento (01/out) ainda entra na fatura que vence 08/out');
select is(fatura_vence('2026-10-02'::date, '33333333-3333-3333-3333-333333333331'), '2026-11-08'::date,
  'fecha 1/vence 8: compra 02/out vai para a fatura de 01/nov, vence 08/nov');
select is(ciclo(fatura_vence('2026-09-10'::date, '33333333-3333-3333-3333-333333333331')), '2026-10-01'::date,
  'vencimento 08/out cai no ciclo de outubro (04/out a 03/nov), depois do salario de 06/out');

select ok(fatura_vencimento_no_ciclo('2026-10-01'::date) between ciclo_inicio('2026-10-01'::date) and ciclo_fim('2026-10-01'::date),
  'vencimento da fatura (04/out) cai dentro do ciclo de outubro');

select * from finish();

rollback;
